import CTDLibSQLite
import XCTest
@testable import TelegramAllLib

/// Messages that did not reach Telegram stay out of an archive and a dump (PsychQuant/che-msg#189).
/// Synthetic messages only.
final class UnsentMessagesTests: XCTestCase {
    private func message(_ id: Int64, _ state: String? = nil) -> [String: Any] {
        ChatArchiverTests.msg(id, Int(id - 9000) / 10, outgoing: state != nil)
            .merging(state.map { ["sending_state": $0] } ?? [:]) { $1 }
    }

    private func directory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unsent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Archives `messages` (newest first) above bookmark 9000, one message a page.
    private func archive(_ messages: [[String: Any]], into dir: URL,
                         kind: ChatArchiver.Source = .tdlib, synced: Bool = true) async throws -> ChatArchiver.Result {
        try await ChatArchiver(source: ChatArchiverTests.FakeSource(messages), sourceKind: kind, isSynced: { synced }, pageSize: 1)
            .archive(.init(chatId: 777, outputDir: dir, afterMessageId: 9000, utcOffset: "+08:00"))
    }

    private func archivedIds(in dir: URL) -> [Int64] {
        let file = dir.appendingPathComponent("777/2026-10-11.md")
        return (try? String(contentsOf: file, encoding: .utf8)).map { ArchiveDayFile.parseBlocks($0).map(\.id) } ?? []
    }

    private func object(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    // spectra-scenario: telegram-chat-archive / Failed file in the archived range / what a run leaves out
    // spectra-scenario: telegram-chat-archive / Manifest after unsent messages were left out / the count is there only when it is not zero
    func testAnArchiveLeavesOutWhatWasNotSent() async throws {
        typealias Row = (messages: [(Int64, String?)], written: [Int64], unsent: Int?, unsafe: String?)
        let rows: [Row] = [
            ([(9100, nil)], [9100], nil, nil),
            ([(9100, nil), (9200, "failed"), (9300, nil)], [9100, 9300], 1, nil),
            ([(9200, "failed")], [], 1, nil),
            ([(9100, nil), (9200, "pending")], [9100], 1, "pending-message"),
            ([(9100, nil), (9200, "pending"), (9300, nil)], [9100, 9300], 1, "pending-message"),
            ([(9100, nil), (9200, "failed"), (9300, "pending")], [9100], 2, "pending-message"),
        ]
        for row in rows {
            let dir = try directory()
            let below = message(8900, "pending")   // under the bookmark: not in range, not counted
            let result = try await archive(row.messages.reversed().map { message($0.0, $0.1) } + [message(9000), below], into: dir)
            let manifest = try object(result.manifestJSON())
            let label = "\(row.messages)"
            XCTAssertEqual(archivedIds(in: dir), row.written, label)
            XCTAssertEqual(manifest["unsent_messages_skipped"] as? Int, row.unsent, label)
            XCTAssertEqual(manifest["new_messages"] as? Int, row.written.count, label)
            XCTAssertEqual((manifest["newest_message_id"] as? NSNumber)?.int64Value, row.written.last, label)
            XCTAssertEqual(manifest["bookmark_safe"] as? Bool, row.unsafe == nil, label)
            XCTAssertEqual(manifest["bookmark_unsafe_reason"] as? String, row.unsafe, label)
            XCTAssertEqual(manifest["complete"] as? Bool, true, label)
        }
    }

    // spectra-scenario: telegram-chat-archive / Message still being sent / a file sent between two runs
    func testAMessageSentAfterTheRunIsArchivedByTheNextOne() async throws {
        let dir = try directory()
        let first = try await archive([message(9300), message(9150, "pending"), message(9100), message(9000)], into: dir)
        XCTAssertEqual(first.newestMessageId, 9300)
        XCTAssertFalse(first.bookmarkSafe)
        XCTAssertEqual(archivedIds(in: dir), [9100, 9300])

        // Telegram accepted it before 9300, so its id is below the newest message of the first run.
        let second = try await archive([message(9300), message(9250), message(9100), message(9000)], into: dir)
        XCTAssertEqual(second.newMessages, 1)
        XCTAssertTrue(second.bookmarkSafe)
        XCTAssertEqual(archivedIds(in: dir), [9100, 9250, 9300])
    }

    /// It can get a date in the range when Telegram accepts it.
    func testAPendingMessageJustBeforeTheStartDateHoldsTheBookmark() async throws {
        let since = try XCTUnwrap(ChatArchiverTests.msg(9200, 20)["date"] as? NSNumber).doubleValue
        for (state, reason) in [("pending", "pending-message"), ("failed", nil)] as [(String, String?)] {
            let result = try await ChatArchiver(source: ChatArchiverTests.FakeSource([message(9200), message(9100, state)]),
                                                sourceKind: .tdlib, isSynced: { true })
                .archive(.init(chatId: 777, outputDir: try directory(), since: Date(timeIntervalSince1970: since), utcOffset: "+08:00"))
            XCTAssertEqual(result.bookmarkUnsafeReason, reason, state)
            XCTAssertEqual(result.unsentMessagesSkipped, 0, state)
        }
    }

    // spectra-scenario: telegram-chat-archive / TDLib not synced / bookmark safety table
    func testBookmarkSafetyTable() async throws {
        final class Stuck: ArchiveHistorySource {   // repeats its page, so paging never reaches the bound
            let messages: [[String: Any]]
            init(_ messages: [[String: Any]]) { self.messages = messages }
            func page(chatId: Int64, fromMessageId: Int64, limit: Int) async throws -> [[String: Any]] { messages }
        }
        for pending in [false, true] {
            let messages = [message(9100, pending ? "pending" : nil)]
            func reason(_ source: ArchiveHistorySource, _ kind: ChatArchiver.Source = .tdlib, synced: Bool = true) async throws -> String? {
                let result = try await ChatArchiver(source: source, sourceKind: kind, isSynced: { synced })
                    .archive(.init(chatId: 777, outputDir: try directory(), utcOffset: "+08:00"))
                XCTAssertEqual(result.bookmarkSafe, result.bookmarkUnsafeReason == nil)
                return result.bookmarkUnsafeReason
            }
            let whole = ChatArchiverTests.FakeSource(messages)
            let safe = try await reason(whole)
            XCTAssertEqual(safe, pending ? "pending-message" : nil)
            let stuck = try await reason(Stuck(messages))
            XCTAssertEqual(stuck, "incomplete")
            let updating = try await reason(whole, synced: false)
            XCTAssertEqual(updating, "not-synced")
            let cached = try await reason(whole, .localCache, synced: false)
            XCTAssertEqual(cached, "local-cache")
        }
    }

    private struct Source: MarkdownExportSource {
        let history: [[String: Any]]
        func getChat(chatId: Int64) async throws -> String { #"{"title":"T","type":"private"}"# }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) async throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: history), as: UTF8.self)
        }
        func getUser(userId: Int64) async throws -> String { "{}" }
    }

    // spectra-scenario: telegram-history-export / Unsent messages in the dumped range / what a dump leaves out
    // spectra-scenario: telegram-history-export / Dump summary after unsent messages were left out / the count in the summary
    func testADumpLeavesOutWhatWasNotSent() async throws {
        for (states, unsent) in [(["pending", "failed"], 2), (["failed"], 1), ([], nil)] as [([String], Int?)] {
            let output = try directory().appendingPathComponent("chat.md")
            let history = states.enumerated().map { message(9200 + Int64($0.offset), $0.element) } + [message(9100)]
            let summary = try object(try await MarkdownExporter(client: Source(history: history))
                .dumpChatToMarkdown(chatId: 777, outputPath: output.path))
            XCTAssertEqual(summary["message_count"] as? Int, 1, "\(states)")
            XCTAssertEqual(summary["unsent_messages_skipped"] as? Int, unsent, "\(states)")
            let markdown = try String(contentsOf: output, encoding: .utf8)
            XCTAssertTrue(markdown.contains("訊息數：1") && markdown.contains("m9100\n"), markdown)
            XCTAssertFalse(markdown.contains("m920"), markdown)
        }
    }

    /// The local cache stores a failed message, not one that is still being sent.
    // spectra-scenario: telegram-history-export / Failed message in a dump from the local cache / a cached failed message
    // spectra-scenario: telegram-chat-archive / Failed message in the local cache / a cached failed message is not archived
    func testTheLocalCacheLeavesOutAFailedMessage() async throws {
        let dir = try LocalReaderFixture.copy(for: self)
        let db = try LocalReaderFixture.openAsWriter(dir)
        LocalReaderFixture.putDialog(db, id: 4242, order: 300, folder: 0)
        LocalReaderFixture.putCommon(db, "us4242", LocalReaderRecords.user("Bob", "Chen"))
        for (id, text, failed) in [(5_242_880, "arrived", false), (6_291_456, "never sent", true)] as [(Int64, String, Bool)] {
            LocalReaderFixture.putMessage(db, chat: 4242, id: id, sender: 1000, data: LocalReaderRecords.message(
                id: id, sender: 1000, date: 1_760_000_000, outgoing: true, text: text, failed: failed))
        }
        XCTAssertEqual(tdsqlite3_close(db), TDSQLITE_OK)
        let reader = LocalTDLibReader(directory: dir.path)

        let output = try directory()
        let dump = try await reader.dumpChatToMarkdown(chatId: 4242, outputPath: output.appendingPathComponent("chat.md").path)
        let summary = try object(dump.json)
        XCTAssertEqual(summary["message_count"] as? Int, 1)
        XCTAssertEqual(summary["unsent_messages_skipped"] as? Int, 1)
        let markdown = try String(contentsOf: output.appendingPathComponent("chat.md"), encoding: .utf8)
        XCTAssertTrue(markdown.contains("arrived"), markdown)
        XCTAssertFalse(markdown.contains("never sent"), markdown)

        let result = try await ChatArchiver.localCache(LocalCacheHistorySource(reader: reader))
            .archive(.init(chatId: 4242, outputDir: output, utcOffset: "+08:00"))
        let manifest = try object(result.manifestJSON())
        XCTAssertEqual(manifest["new_messages"] as? Int, 1)
        XCTAssertEqual(manifest["unsent_messages_skipped"] as? Int, 1)
        XCTAssertEqual((manifest["newest_message_id"] as? NSNumber)?.int64Value, 5_242_880)
        XCTAssertEqual(manifest["bookmark_unsafe_reason"] as? String, "local-cache")
        let day = try String(contentsOf: output.appendingPathComponent("4242/2025-10-09.md"), encoding: .utf8)
        XCTAssertFalse(day.contains("never sent"), day)
    }
}
