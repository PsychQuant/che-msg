import Foundation
import LineLocalReader
import LineChatKit
import CheMCPKit

/// Per-server capability selection. The executable never accepts credentials,
/// source paths, test fixtures or a decoder chosen by a tool caller.
actor LineService {
    static func native(_ attempt: Result<VerifiedConversation, ReadFailure>) -> LineService {
        switch attempt {
        case .success(let proof):
            return LineService(probe: { proof.status() },
                               operations: [.chats, .chat, .chatSearch, .history, .search],
                               snapshot: { [try proof.snapshot()] }, appState: { proof.lineState() },
                               scope: proof.scope)
        case .failure(let failure):
            return LineService(probe: { .verificationFailed(failure.reason) })
        }
    }

    typealias Downloader = @Sendable (String?) async throws -> LoadedSummary
    typealias ChatListSearch = @Sendable (String, Int) async throws -> ChatListResult
    private let download: Downloader?
    private let chatList: ChatListSearch?
    private var downloading = false
    let tools: [Tool]
    private let routes: [String: Route]
    private let sourceMode: AccountSnapshot.Origin
    private var background: BackgroundStore?
    private nonisolated let probe: (@Sendable () -> LocalStatus)?
    private let snapshot: (@Sendable () throws -> [AccountSnapshot])?
    private let output: LocalOutput?
    private let scope: NativeScope?
    private let queries = QuerySession()

    init(probe: @escaping @Sendable () -> LocalStatus = { NativeProbe().inspect() },
         operations: Set<ReadOperation> = [], snapshot: (@Sendable () throws -> [AccountSnapshot])? = nil,
         output: LocalOutput? = nil, outputs: Set<OutputOperation> = [],
         appState: @escaping @Sendable () -> LineAppState = LineAppState.current,
         scope: NativeScope? = nil) {
        download = nil
        chatList = nil
        sourceMode = .native
        self.scope = scope
        let readerOperations = snapshot == nil ? nil : operations
        self.probe = { probe().reportingReader(readerOperations) }
        if let snapshot {
            self.snapshot = {
                if let refusal = appState().refusal { throw ReadFailure(refusal) }
                let result = try snapshot()
                guard appState() == .closed else { throw ReadFailure("line_state_changed") }
                return result
            }
        } else {
            self.snapshot = nil
        }
        self.output = output
        var available: [Route] = [.status]
        if snapshot != nil {
            available += ReadOperation.allCases.filter(operations.contains).map(Route.read)
            if output != nil {
                available += OutputOperation.allCases.filter(outputs.contains).map(Route.output)
            }
        }
        routes = Dictionary(uniqueKeysWithValues: available.map { ($0.name, $0) })
        tools = available.map(\.tool)
    }

    /// Only the host can opt in to an action. Queries never touch AX.
    init(exports reader: ExportReader, download: Downloader? = nil, chatList: ChatListSearch? = nil) {
        self.init(mode: .exportFile, download: download, chatList: chatList) { try reader.snapshot() }
    }

    init(library: LoadedLibrary, download: Downloader? = nil, chatList: ChatListSearch? = nil) {
        self.init(mode: .exportFile, library: true, download: download, chatList: chatList) { try library.snapshot() }
    }

    init(background store: BackgroundStore) {
        self.init(mode: .background, background: store)
    }

    private init(mode: AccountSnapshot.Origin, background: BackgroundStore? = nil,
                 library: Bool = false, download: Downloader? = nil, chatList: ChatListSearch? = nil,
                 read: (@Sendable () throws -> AccountSnapshot)? = nil) {
        self.download = download
        self.chatList = chatList
        self.background = background
        sourceMode = mode
        scope = nil
        probe = nil
        output = nil
        if let read {
            snapshot = { [try read()] }
        } else { snapshot = nil }
        var available: [Route] = [.read(.chats), .read(.chat), .read(.chatSearch), .read(.history), .read(.search)]
        if chatList != nil { available.append(.chatList) }
        if download != nil { available.append(.download) }
        routes = Dictionary(uniqueKeysWithValues: available.map { ($0.name, $0) })
        tools = available.map { $0.makeTool(export: true, background: mode == .background, library: library) }
    }

    nonisolated func localStatus() -> LocalStatus { probe?() ?? .verificationFailed("unknown") }

    func call(_ name: String, arguments args: [String: Value]) async throws -> CallTool.Result {
        guard let route = routes[name] else { throw MCPError.invalidParams("Unknown tool") }
        do {
            try route.definition.validate(args)
            if case .status = route { return try result(localStatus()) }
            if case .download = route {
                guard let download else { throw ReadFailure("reader_unavailable") }
                guard !downloading else { throw ReadFailure("capture_busy") }
                downloading = true
                defer { downloading = false }
                let receipt = try await download(args["chat_title"]?.stringValue)
                guard ["created", "updated", "current"].contains(receipt.status),
                      receipt.messages > 0, receipt.added >= 0, receipt.matched >= 0,
                      receipt.added + receipt.matched <= receipt.messages, receipt.skipped >= 0
                else { throw ReadFailure("capture_unavailable") }
                return try result(receipt)
            }
            if case .chatList = route {
                guard let chatList, let query = args["query"]?.stringValue else { throw ReadFailure("reader_unavailable") }
                return try result(await chatList(query, args["limit"]?.intValue ?? route.definition.limit))
            }
            func string(_ key: String) -> String? { args[key]?.stringValue }
            if let scope {
                if let account = string("account_id"), account.utf8.elementsEqual(scope.account.utf8) == false {
                    throw ReadFailure("account_not_found")
                }
                if let chat = string("chat_id"), chat.utf8.elementsEqual(scope.chat.utf8) == false {
                    throw ReadFailure("chat_not_found")
                }
            }
            func required(_ key: String) throws -> String {
                guard let value = string(key) else { throw ReadFailure("invalid_arguments") }
                return value
            }
            let accounts: [AccountSnapshot]
            if let store = background {
                let pinned = try store.pinned()
                let account = try pinned.snapshot()
                background = pinned
                accounts = [account]
            } else if let snapshot {
                accounts = try snapshot()
            } else { throw ReadFailure("reader_unavailable") }
            switch route {
            case let .read(operation):
                let request = Query(operation, accountID: string("account_id"), chatID: string("chat_id"),
                                    userID: string("user_id"), query: string("query"), since: string("since_date"),
                                    until: string("until_date"), from: string("from_message_id"), cursor: string("cursor"),
                                    limit: args["limit"]?.intValue, maxMessages: args["max_messages"]?.intValue)
                return try result(queries.read(request, from: accounts))
            case let .output(operation):
                guard let output else { throw ReadFailure("output_unavailable") }
                let account = try AccountSnapshot.select(string("account_id"), from: accounts)
                let request: OutputRequest
                switch operation {
                case .dump:
                    request = .dump(path: try required("output_path"), since: string("since_date"),
                                    until: string("until_date"), maxMessages: args["max_messages"]?.intValue ?? 5000)
                case .archive:
                    request = .archive(directory: try required("output_dir"))
                case .media:
                    request = .media(directory: try required("output_dir"), messageID: try required("message_id"))
                }
                return try result(output.write(request, account: account, chatID: required("chat_id")))
            case .status, .download, .chatList:
                throw ReadFailure("reader_unavailable")
            }
        } catch {
            return try result(ToolFailure(error, mode: [.download, .chatList].contains(route) ? .background : sourceMode), error: true)
        }
    }

    private func result(_ value: some Encodable, error: Bool = false) throws -> CallTool.Result {
        let json = try lineJSON(value)
        let structured = try JSONDecoder().decode(Value.self, from: json)
        let text = String(decoding: json, as: UTF8.self)
        return CallTool.Result(content: [.text(text)],
                               structuredContent: Optional.some(structured), isError: error)
    }
}

private struct ToolFailure: Encodable {
    let accessPath: String
    let source: String?
    let type: String
    let reason: String
    let message: String
    let retryable: Bool

    init(_ error: Error, mode: AccountSnapshot.Origin) {
        accessPath = mode.path
        source = mode == .native ? nil : mode.source
        // A source error can contain paths and payloads. Only known codes cross MCP.
        let code = (error as? ReadFailure)?.reason ?? "unknown"
        retryable = code == "store_busy" || code == "archive_busy" || code == "capture_busy"
        switch code {
        case "accessibility_required":
            type = "permission_required"
            reason = code
            message = "請從執行 MCP 的環境執行 CheLineMCP --setup，只授權操作 LINE，再用 --check-accessibility 確認。"
        case "line_activated", "line_not_background", "background_unconfirmed", "background_protection_lost",
             "background_protection_unavailable", "activation_monitor_unavailable", "visibility_unconfirmed":
            type = "background_unavailable"
            reason = code
            message = "無法確認 LINE 全程留在背景，已停止操作。請先確認 LINE 已回到背景及目前選取的聊天室。"
        case "history_gap", "insufficient_overlap", "ambiguous_overlap", "incomplete_history",
             "unsupported_row", "unreadable_row", "empty_view", "text_unavailable", "view_too_large":
            type = "incomplete_history"
            reason = code
            message = "已載入的內容不足，或無法唯一核對舊紀錄。未接續舊檔，也不會開啟儲存視窗。"
        case "restore_unconfirmed", "selection_unconfirmed":
            type = "selection_unconfirmed"
            reason = code
            message = "無法確認聊天室切換或復原結果，已停止操作，未寫入訊息。"
        case "chat_ambiguous":
            type = "target_unavailable"
            reason = code
            message = "要下載的聊天室名稱不是唯一的：有兩個以上的聊天室可能是這個名稱，沒有切換。請在 LINE 裡把其中一個改名，再試一次。"
        case "open_chat_ambiguous":
            type = "target_unavailable"
            reason = "chat_ambiguous"
            message = "目前開著的聊天室名稱不是唯一的：另有聊天室可能是同一個名稱，切換後不一定回得來，所以沒有切換。請在 LINE 裡把目前開著的聊天室改名，再試一次。"
        case "chat_shares_open_row":
            type = "target_unavailable"
            reason = "chat_ambiguous"
            message = "清單裡只有一列可能是要下載的聊天室，而它也可能是目前開著的聊天室，分不出是哪一個，沒有切換。請確認要下載的名稱一字不差；名稱沒錯時，請在 LINE 裡把目前開著的聊天室改名，再試一次。"
        case "other_chat_opened":
            type = "target_unavailable"
            reason = code
            message = "打開的是名稱相近的另一個聊天室，已回到原本的聊天室，沒有存下訊息。那個聊天室可能顯示已讀。請先在 LINE 裡打開要的聊天室，再不指定名稱執行。"
        case "chat_window_not_found", "chat_title_unavailable", "sidebar_unavailable":
            type = "target_unavailable"
            reason = code
            message = "無法依完整名稱找到唯一可操作的 LINE 聊天室，未改用其他聊天室。名稱要一字不差，表情符號也算。可用 search_chat_list 以部分名稱查出完整名稱。"
        case "chat_list_unavailable":
            type = "target_unavailable"
            reason = code
            message = "讀不到 LINE 的聊天清單。請確認 LINE 的主視窗開著、左側顯示聊天清單，而且已選取一個聊天室，再試一次。"
        case "capture_busy", "line_not_identified", "unexpected_panel", "window_unconfirmed",
             "view_changed", "chat_unconfirmed", "panel_changed", "chat_menu_unavailable",
             "menu_unconfirmed", "press_required", "panel_unconfirmed", "action_unconfirmed",
             "cancel_unconfirmed", "destination_unconfirmed", "name_unconfirmed", "replacement_refused",
             "save_unconfirmed":
            type = "capture_failed"
            reason = code
            message = "無法確認下載條件。請檢查 LINE 是否仍在背景、原聊天室是否可用。"
        case "select_one_export", "incomplete_base", "invalid_journal":
            type = "local_data_unavailable"
            reason = code
            message = "請確認只選定一份可讀的匯出檔，且更新紀錄仍對應這份檔案。"
        case "unsupported_export", "unsafe_export", "export_missing", "export_too_large":
            type = "local_data_unavailable"
            reason = code
            message = "請確認指定的 LINE 文字匯出檔是否存在，並檢查格式、大小及檔案權限。"
        case "line_running", "line_state_unknown", "line_state_changed":
            type = "local_data_unavailable"
            reason = code
            message = "只能在確認 LINE 已關閉時讀取本機資料。此次沒有傳回對話。"
        case "invalid_arguments", "invalid_cursor", "timezone_unknown", "source_changed":
            type = "invalid_request"
            reason = code
            message = "請確認參數、時區及資料版本，必要時重新查詢。"
        case "account_required", "account_not_found", "user_not_found", "identity_ambiguous",
             "message_not_found", "chat_not_found", "contacts_unavailable", "identity_unavailable",
             "membership_unavailable", "media_not_cached", "reader_unavailable", "store_missing",
             "protected_store", "permission_denied", "store_busy", "unsupported_version", "unrecognized_header",
             "short_header", "multiple_stores", "unsafe_source", "open_failed", "read_failed",
             "sqlite_notadb", "sqlite_corrupt",
             "unsafe_session", "unsupported_schema", "invalid_record", "snapshot_too_large":
            type = "local_data_unavailable"
            reason = code
            message = "無法從指定的本機來源確認資料，未變更帳號或改用其他路徑。"
        case "journal_full", "clock_changed", "output_unavailable", "output_exists", "unsafe_output", "output_changed", "media_conflict",
             "invalid_archive", "archive_busy", "timezone_changed", "day_too_large":
            type = "output_failed"
            reason = code
            message = "未能完成本機輸出，請檢查授權目錄與既有檔案。"
        default:
            type = "local_data_unavailable"
            reason = "unknown"
            message = "無法確認本機資料狀態。"
        }
    }
}
