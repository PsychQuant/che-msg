import Foundation
import LineLocalReader
import LineChatKit
import CheMCPKit

enum OutputOperation: String, CaseIterable, Sendable {
    case dump = "dump_chat_to_markdown"
    case archive = "archive_chat_to_markdown"
    case media = "download_message_media"
}

/// A single declaration drives discovery, authorization and validation.
/// No string supplied by a caller can introduce a new route.
enum Route: Hashable, Sendable {
    case status
    case download
    case chatList
    case read(ReadOperation)
    case output(OutputOperation)

    var name: String {
        switch self {
        case .status: return "get_local_status"
        case .download: return "download_chat_history"
        case .chatList: return "search_chat_list"
        case .read(let operation): return operation.rawValue
        case .output(let operation): return operation.rawValue
        }
    }

    var definition: Definition {
        let account = ["account_id"]
        let page = account + ["limit", "cursor"]
        let days = ["since_date", "until_date"]
        switch self {
        case .download:
            return Definition("只擷取 LINE 已載入的訊息，並在私有資料夾保存可核對的片段。可用 chat_title 指定已經在 LINE 裡打開的聊天室，要寫完整名稱（只知道一部分時先用 search_chat_list 查）。沒有打開時不擷取，請使用者打開它、回到原本的 App 後再試一次。工具不會自行切換聊天室，因為那會讓 LINE 跳到前景，也可能顯示已讀。需要輔助使用權限，不會開啟儲存視窗或傳送訊息。回傳筆數和範圍，無法保證完整歷史。", optional: ["chat_title"])
        case .chatList:
            return Definition("用名稱的一部分搜尋 LINE 的聊天清單，還沒下載過的聊天室也找得到。要下載時，請使用者先在 LINE 裡打開那個聊天室，再把 title 交給 download_chat_history。只讀清單，不切換聊天室，不觸發已讀。只比對名稱，不回傳訊息。unique 是 false 表示清單裡還有別的列可能是這個名稱。whole_name 是 false 表示名稱在「, 」之後可能還有，title 不一定完整，這時請使用者只打開那個聊天室，再不指定名稱下載。unreadable_row_count 是讀不到名稱的列數，不是 0 時，找不到不代表沒有這個聊天室。需要輔助使用權限。", ["query"], optional: ["limit"], limit: 20)
        case .status:
            return Definition("分別檢查 LINE 資料庫檔頭（reason）和訊息讀取器（reader_status）。不讀取對話，不啟動 LINE，不連網。")
        case .read(.chats):
            return Definition("列出本機可見的聊天室。", optional: page)
        case .read(.chat):
            return Definition("取得指定聊天室的本機資料。", ["chat_id"], optional: account)
        case .read(.chatSearch):
            return Definition("依標題搜尋本機聊天室。", ["query"], optional: page, limit: 20)
        case .read(.history):
            return Definition("由新至舊讀取快取訊息。起點不含該則，日期包含起訖日。",
                              ["chat_id"], optional: page + days + ["from_message_id", "max_messages"])
        case .read(.search):
            return Definition("搜尋指定聊天室內已快取的訊息，以字面比對，忽略大小寫。",
                              ["chat_id", "query"], optional: page + days)
        case .read(.me):
            return Definition("讀取可核實的本機本人資料。", optional: account)
        case .read(.user):
            return Definition("依識別碼查本機使用者資料。", ["user_id"], optional: account)
        case .read(.contacts):
            return Definition("列出本機已核實的好友。", optional: page, limit: 200)
        case .read(.members):
            return Definition("列出本機已核實的群組成員。", ["chat_id"], optional: page, limit: 200)
        case .output(.dump):
            return Definition("在指定的輸出目錄建立 Markdown。只回傳摘要，不覆蓋現有檔案。",
                              ["chat_id", "output_path"], optional: account + days + ["max_messages"])
        case .output(.archive):
            return Definition("將已快取的訊息與附件按日合併至指定輸出目錄。",
                              ["chat_id", "output_dir"], optional: account)
        case .output(.media):
            return Definition("另存完整本機附件，不連網下載。",
                              ["chat_id", "message_id", "output_dir"], optional: account)
        }
    }

    var tool: Tool { makeTool(export: false) }

    func makeTool(export: Bool, background: Bool = false, library: Bool = false) -> Tool {
        let writing: Bool
        switch self {
        case .download, .output: writing = true
        default: writing = false
        }
        let fields = definition
        let description: String
        if export {
            switch self {
            case .read(.chats): description = "列出指定的 LINE 匯出檔，每份檔案代表一個聊天室快照。"
            case .read(.chat): description = "取得單一 LINE 匯出檔的聊天室資料。"
            case .read(.chatSearch): description = "依標題搜尋 LINE 匯出檔。"
            case .read(.history): description = "由新到舊讀取指定聊天室的匯出訊息，日期包含起訖日。"
            case .read(.search): description = "在指定聊天室的匯出文字中搜尋，依字面比對並忽略大小寫。"
            default: description = fields.description
            }
        } else { description = fields.description }
        let note: String
        if library && self != .download && self != .chatList {
            note = " 包含私有目錄中已確認的背景片段，不會自行擷取。沒有傳送日期的訊息依觀察時間排序及篩選。"
        } else if background {
            note = " 資料含本機已確認的背景更新。未提供傳送日期的紀錄依觀察時間排序及篩選，可能有缺漏。"
        } else { note = "" }
        return Tool(name: name, description: description + note, inputSchema: fields.schema,
                    annotations: .init(readOnlyHint: !writing, destructiveHint: false,
                                       idempotentHint: self != .download, openWorldHint: false))
    }
}

struct Definition {
    let description: String
    let required: [String]
    let optional: [String]
    let limit: Int

    init(_ description: String, _ required: [String] = [], optional: [String] = [], limit: Int = 50) {
        self.description = description
        self.required = required
        self.optional = optional
        self.limit = limit
    }

    private func numeric(_ key: String) -> Bool { key == "limit" || key == "max_messages" }

    var schema: Value {
        var properties: [String: Value] = [:]
        for key in required + optional {
            if numeric(key) {
                var constraints: [String: Value] = ["type": "integer", "minimum": 1, "maximum": 10000]
                if key == "limit" { constraints["default"] = .int(limit) }
                if key == "max_messages" && required.contains("output_path") { constraints["default"] = 5000 }
                properties[key] = .object(constraints)
            } else {
                var constraints: [String: Value] = ["type": "string", "minLength": 1, "maxLength": 4096]
                if key == "chat_title" { constraints["maxLength"] = 256 }
                if key.hasSuffix("_date") { constraints["format"] = "date" }
                properties[key] = .object(constraints)
            }
        }
        return .object(["type": "object", "properties": .object(properties),
                        "required": .array(required.map(Value.string)), "additionalProperties": false])
    }

    func validate(_ arguments: [String: Value]) throws {
        let invalid = ReadFailure("invalid_arguments")
        guard required.allSatisfy({ arguments[$0] != nil }),
              arguments["cursor"] == nil || arguments["from_message_id"] == nil else { throw invalid }
        for (key, value) in arguments {
            guard required.contains(key) || optional.contains(key) else { throw invalid }
            if numeric(key) {
                guard let number = value.intValue, (1...10_000).contains(number) else { throw invalid }
            } else {
                guard let text = value.stringValue, text.utf8.count <= 4096, !text.contains("\0"),
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid }
                if key == "chat_title" && !ChatWindow.validTitle(text) { throw invalid }
            }
        }
    }
}
