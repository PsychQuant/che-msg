import Foundation
import Testing
@testable import LineLocalReader

struct ExportReaderTests {
    let sample = """
    [LINE] 與讀書會的聊天記錄
    儲存日期：2026/12/15 20:00

    2026/12/14（一）
    上午12:05\t小 明\t第一行
    下午01:30\t小 明\t"集合時間
    週三 ""下午"" 開會"
    2026.12.15 星期二
    14:01\t小晴\t好
    14:01\t小晴\t好
    """

    // spectra-scenario: line-ax-export / Preserve chat history
    // spectra-scenario: line-ax-export / Preserve chat history / Duplicate messages
    @Test func duplicatesDatesMultilineAndStableIds() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("test.txt")
            try Data(("\u{feff}" + sample.replacingOccurrences(of: "\n", with: "\r\n")).utf8).write(to: file)
            let reader = ExportReader(root: file, zone: taipei)
            let account = try reader.snapshot()
            let chat = try #require(account.chats.first)
            #expect(chat.title == "讀書會")
            #expect(chat.messages.count == 4 && chat.undecodable == 0)
            #expect(chat.messages.last?.sender.displayName == "小 明")
            #expect(chat.messages.last?.isOutgoing == nil)
            #expect(chat.messages[2].text == "集合時間\n週三 \"下午\" 開會")
            #expect(chat.messages.last?.sentAt == ISO8601DateFormatter().date(from: "2026-12-14T00:05:00+08:00"))
            #expect(chat.messages[2].sentAt == ISO8601DateFormatter().date(from: "2026-12-14T13:30:00+08:00"))
            let q = QuerySession()
            let start = Query(.history, chatID: chat.chatID, limit: 1)
            let page = try q.read(start, from: [account])
            let token = try #require(page.nextCursor)
            let next = Query(.history, chatID: chat.chatID, cursor: token, limit: 1)
            let following = try q.read(next, from: [reader.snapshot()])
            #expect(page.ids != following.ids)
            #expect([page.ids[0], following.ids[0]] == chat.messages.prefix(2).map(\.messageID))
            #expect(page.source == "line-export" && page.accessPath != "path0")
            let changed = sample + "\n14:05\t小晴\t晚點見"
            try Data(changed.utf8).write(to: file)
            #expect(throws: ReadFailure("source_changed")) { try q.read(next, from: [reader.snapshot()]) }
        }
    }

    @Test func macExportStartsWithWeekdayAndHasNoSenderDelimiter() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("anonymous.txt")
            let sample = """
            2026.12.14 星期一
            08:02 小 明 集合
            接續說明

            欄一\t欄二\t欄三
            09:00沒有分隔空格
            11:30 系統通知
            2026.12.15 星期二
            14:00 同一則
            14:00 同一則
            """
            try Data(("\u{feff}" + sample.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n").utf8).write(to: file)
            let a = try ExportReader(root: file, zone: taipei).snapshot()
            let chat = try #require(a.chats.first)
            #expect(chat.title == nil)
            #expect(chat.undecodable == 0)
            try #require(chat.messages.count == 4)
            #expect(chat.messages.allSatisfy { $0.sender.displayName == nil && $0.isOutgoing == nil })
            #expect(chat.messages[0].messageID != chat.messages[1].messageID)
            #expect(chat.messages[2].text == "系統通知")
            #expect(chat.messages[3].text == "小 明 集合\n接續說明\n\n欄一\t欄二\t欄三\n09:00沒有分隔空格")
            let q = QuerySession()
            let page = try q.read(Query(.search, chatID: chat.chatID, query: "欄二"), from: [a])
            #expect(page.ids == [chat.messages[3].messageID])
            #expect(page.skippedCount == 0 && page.partialReasons.contains("sender_unavailable"))
            #expect(try q.read(Query(.history, chatID: chat.chatID, since: "2026-12-15"), from: [a]).items.count == 2)
        }
    }

    @Test func unrelatedHeaderlessTextCannotMasqueradeAsAnExport() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("unrelated.txt")
            for invalid in [
                "2026.12.14\n10:00 一般行事曆",
                "2026.12.14 星期二\n10:00 星期對不上",
                "2026.02.30 星期一\n10:00 日期不存在",
                "2026.12.14 星期一\n25:01 無效時間",
                "2026.12.14 星期一\n文字記錄\n10:00 不是第一筆",
                "2026.12.14 星期一\n10:00 第一筆\n2026.12.15 星期三\n09:00 日期不可靠"
            ] {
                try Data(invalid.utf8).write(to: file)
                #expect(throws: ReadFailure("unsupported_export")) { try ExportReader(root: file).snapshot() }
            }
        }
    }

    @Test func datesAndTabsWithinAQuotedMessageStayInTheBody() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("quoted.txt")
            let quoted = """
            [LINE] Chat history with Room
            2026-12-14 Mon
            09:00\tA\t"引用
            2027/01/01
            09:45\tB\t這仍然是引用
            尾端有成對引號 ""範例""
            結束"
            10:00\tB\t下一則
            11:00\tC\t"沒有結尾
            12:00\tD\t最後一則
            """
            try Data(quoted.utf8).write(to: file)
            let a = try ExportReader(root: file, zone: taipei).snapshot()
            let chat = try #require(a.chats.first)
            #expect(chat.messages.count == 4)
            #expect(chat.messages.last?.text == "引用\n2027/01/01\n09:45\tB\t這仍然是引用\n尾端有成對引號 \"範例\"\n結束")
            #expect(chat.undecodable == 1)
            #expect(chat.messages.first?.text == "最後一則")
            let page = try QuerySession().read(Query(.history, chatID: chat.chatID, until: "2026-12-14"), from: [a])
            #expect(page.items.count == 4)
        }
    }

    @Test func metadataAndAmbiguousSender() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("mac.txt")
            let content = "[LINE] Chat history with Room\n2026-12-14 Mon\n1:35 PM Someone said hi\n14:13:27\tMe\t[Photo]"
            try Data(content.utf8).write(to: file)
            let a = try ExportReader(root: file, zone: taipei).snapshot()
            let chat = try #require(a.chats.first)
            #expect(chat.messages.first?.type == "photo")
            #expect(chat.messages.last?.sender.displayName == nil)
            #expect(chat.messages.last?.text == "Someone said hi")
            let p = try QuerySession().read(Query(.history, chatID: chat.chatID), from: [a])
            let json = try #require(JSONSerialization.jsonObject(with: lineJSON(p)) as? [String: Any])
            #expect(json["timezone_basis"] as? String == "reader")
            #expect(json["attachments_included"] as? Bool == false)
            #expect(json["skipped_count"] as? Int == 1)
        }
    }

    @Test func changingAnEarlierFileInvalidatesTheWholeBatch() throws {
        try withScratch { root in
            let first = root.appendingPathComponent("a.txt")
            try Data(sample.utf8).write(to: first)
            try Data(sample.utf8).write(to: root.appendingPathComponent("b.txt"))
            let reader = ExportReader(root: root)
            #expect(throws: ReadFailure("source_changed")) {
                try reader.forEachFile { name, _ in
                    if name == "b.txt" {
                        let handle = try FileHandle(forWritingTo: first)
                        defer { try? handle.close() }
                        try handle.seekToEnd()
                        try handle.write(contentsOf: Data("\n19:55\t小明\t晚安".utf8))
                    }
                }
            }
        }
    }

    @Test func preserveOrderAndNoTitleMerging() throws {
        try withScratch { root in
            for name in ["[LINE] a.txt", "[LINE] b.txt"] {
                try Data(sample.utf8).write(to: root.appendingPathComponent(name))
            }
            let a = try ExportReader(root: root).snapshot()
            #expect(a.chats.count == 2)
            #expect(a.chats[0].chatID != a.chats[1].chatID)
            #expect(a.chats[0].messages[0].messageID != a.chats[1].messages[0].messageID)
        }
    }

    @Test func gapsAreVisibleAndBadDatesCannotLeakAcrossDays() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("x.txt")
            let bad = sample + "\n2026/02/30 星期一\n13:00\t小明\t錯誤日期\n2026/12/16 星期三\n12:00\t\t系統訊息"
            try Data(bad.utf8).write(to: file)
            let a = try ExportReader(root: file).snapshot()
            let chat = try #require(a.chats.first)
            #expect(chat.undecodable >= 2 && chat.messages.count == 5)
            #expect(chat.messages.first?.type == "system")
            let hit = try QuerySession().read(Query(.search, chatID: chat.chatID, query: "錯誤日期"), from: [a])
            #expect(hit.items.isEmpty && hit.partial && hit.skippedCount >= 2)
        }
    }

    // spectra-scenario: line-ax-export / Reject unrelated input
    // spectra-scenario: line-ax-export / Reject unrelated input / Symbolic link
    @Test func safeFileBoundary() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("x.txt")
            try Data("不是對話記錄：機密".utf8).write(to: file)
            #expect(throws: ReadFailure("unsupported_export")) {try ExportReader(root: file).snapshot()}
            try Data(sample.utf8).write(to: file)
            let link = root.appendingPathComponent("alias.txt")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
            #expect(throws: ReadFailure("unsafe_export")) {try ExportReader(root: link).snapshot()}
            #expect(throws: ReadFailure("export_too_large")) {try ExportReader(root: file, maxBytes: 4).snapshot()}
            try FileManager.default.removeItem(at: link)
            try FileManager.default.linkItem(at: file, to: link)
            #expect(throws: ReadFailure("unsafe_export")) {try ExportReader(root: link).snapshot()}
        }
    }
}
