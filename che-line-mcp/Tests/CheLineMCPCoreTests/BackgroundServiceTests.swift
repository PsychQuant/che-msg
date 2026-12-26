import Foundation
import CheMCPKit
import Testing
@testable import CheLineMCPCore
@testable import LineLocalReader

struct BackgroundServiceTests {
    @Test func openSessionNeverRebindsToReplacedExport() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("chat.txt")
        try Data("[LINE] first\n2025.01.01 星期三\n09:00\tA\tHi\n".utf8).write(to: file)
        let service = LineService(background: BackgroundStore(source: ExportReader(root: file), support: root))
        let listing = try await service.call("get_chats", arguments: [:])
        #expect(listing.isError == false)
        try Data("[LINE] DO-NOT-LEAK\n2025.01.01 星期三\n09:00\tB\tHi\n".utf8).write(to: file, options: .atomic)
        let changed = try await service.call("get_chats", arguments: [:])
        #expect(changed.structuredContent?.objectValue?["reason"] == "source_changed")
        #expect(!String(describing: changed).contains("DO-NOT-LEAK"))
    }

    @Test func onlyOptInSessionCanSeeCommittedData() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("line-combined-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("fixture.txt")
        let contents = "2025.01.01 星期三\n08:00 讀書會在公園集合\n08:01 確定\n08:02 好"
        try Data(contents.utf8).write(to: file)
        let reader = ExportReader(root: file)
        let store = BackgroundStore(source: reader, support: root)
        let old = LineService(exports: reader)
        let service = LineService(background: store)
        let chat = try #require(try store.snapshot().chats.first)
        let args: [String: Value] = ["chat_id": .string(chat.chatID), "query": "新增內容"]
        let first = try await service.call("search_messages", arguments: args)
        #expect(first.structuredContent?.objectValue?["items"]?.arrayValue?.isEmpty == true)
        let frame = ["讀書會在公園集合", "確定", "好", "新增內容", "新增內容"].map { BackgroundRow($0) }
        _ = try store.update(frame, commit: true)
        let second = try await service.call("search_messages", arguments: args)
        let rows = try #require(second.structuredContent?.objectValue?["items"]?.arrayValue)
        try #require(rows.count == 2)
        #expect(rows[0].objectValue?["message_id"] != rows[1].objectValue?["message_id"])
        #expect(rows[0].objectValue?["sent_at"] == .null)
        #expect(rows[0].objectValue?["observed_at"]?.stringValue != nil)
        #expect(second.structuredContent?.objectValue?["source"] == "line-background")
        let original = try await old.call("search_messages", arguments: args)
        #expect(original.structuredContent?.objectValue?["items"]?.arrayValue?.isEmpty == true)
        #expect(try String(contentsOf: file, encoding: .utf8) == contents)
    }
}
