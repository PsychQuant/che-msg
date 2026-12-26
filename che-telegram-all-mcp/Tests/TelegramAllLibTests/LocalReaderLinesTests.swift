import CTDLibSQLite
import CheMCPKit
import XCTest
@testable import CheTelegramAllMCPCore
@testable import TelegramAllLib

/// `get_chat_history` with `format: "lines"` from the local cache, and the names behind it
/// ("Reader answers five tools with the TDLib-mode JSON fields", telegram-local-reader;
/// PsychQuant/che-msg#100). Hand-built rows in a copy of the fixture cache.
final class LocalReaderLinesTests: XCTestCase {
    private typealias Row = (chat: Int64, id: Int64, sender: Int64, date: Int32, text: String)

    /// A cache that knows users 777 and 1001, basic group -42 and channel -1000000000043, with `rows` as messages.
    private func reader(_ rows: [Row] = []) throws -> LocalTDLibReader {
        let dir = try LocalReaderFixture.copy(for: self)
        let db = try LocalReaderFixture.openAsWriter(dir)
        defer { tdsqlite3_close(db) }
        LocalReaderFixture.putCommon(db, "us777", LocalReaderRecords.user("Bob", "Chen"))
        LocalReaderFixture.putCommon(db, "us1001", LocalReaderRecords.user("Ada", "Lovelace"))
        LocalReaderFixture.putCommon(db, "gr42", LocalReaderRecords.basicGroup("Study Group"))
        LocalReaderFixture.putCommon(db, "ch43", LocalReaderRecords.channel("Daily News", megagroup: false))
        for row in rows {
            LocalReaderFixture.putMessage(db, chat: row.chat, id: row.id, sender: row.sender, data: LocalReaderRecords.message(
                id: row.id, sender: row.sender, date: row.date, text: row.text))
        }
        return LocalTDLibReader(directory: dir.path)
    }

    private func lines(_ reader: LocalTDLibReader, chat: Int64) async throws -> String {
        let args = try parseGetChatHistoryArgs(["chat_id": .int(Int(chat)), "format": .string("lines"), "utc_offset": .string("+08:00")])
        return try await historyAnswer(reader.getChatHistory(chatId: chat).json, args) {
            try reader.senderContext(chatId: chat, userIds: $0, chatIds: $1)
        }
    }

    // spectra-scenario: telegram-local-reader / Chat history as lines from the local cache / basic group from the cache
    func testBasicGroupFromTheCache() async throws {
        let answer = try await lines(reader([(-42, 2_097_152, 777, 1_760_000_200, "bye"),
                                             (-42, 1_048_576, 1001, 1_760_000_100, "hello there")]), chat: -42)
        XCTAssertEqual(answer, """
            senders: {"Ada Lovelace":1001,"Bob Chen":777}
            2097152 2025-10-09T16:56:40+08:00 in Bob Chen: bye
            1048576 2025-10-09T16:55:00+08:00 in Ada Lovelace: hello there
            """)
    }

    // spectra-scenario: telegram-local-reader / Sender missing from the cache / user 1009 is not in the cache
    func testSenderMissingFromTheCache() async throws {
        let answer = try await lines(reader([(-42, 1_048_576, 1009, 1_760_000_100, "hi")]), chat: -42)
        XCTAssertEqual(answer, """
            senders: {"User 1009":1009}
            1048576 2025-10-09T16:55:00+08:00 in User 1009: hi
            """)
    }

    // spectra-scenario: telegram-local-reader / Chat type missing from the cache / chat 1009 has messages but no record
    func testChatTypeMissingFromTheCache() async throws {
        let answer = try await lines(reader([(1009, 1_048_576, 1001, 1_760_000_100, "hi")]), chat: 1009)
        XCTAssertEqual(answer, """
            senders: {"Ada Lovelace":1001}
            1048576 2025-10-09T16:55:00+08:00 in Ada Lovelace: hi
            """)
    }

    func testPrivateChatNamesNobody() async throws {
        let answer = try await lines(reader([(777, 1_048_576, 777, 1_760_000_100, "hi")]), chat: 777)
        XCTAssertEqual(answer, "1048576 2025-10-09T16:55:00+08:00 in hi")
    }

    /// Chat titles come from the chat records; a chat without one is left out. A chat whose lines name
    /// nobody gives its type only.
    func testSenderContextFromTheCache() throws {
        let reader = try reader()
        XCTAssertEqual(try reader.senderContext(chatId: -42, userIds: [1001, 1009], chatIds: [-1_000_000_000_043, -7]),
                       SenderContext(chatType: "basic_group", userNames: [1001: "Ada Lovelace", 1009: "User 1009"],
                                     chatTitles: [-1_000_000_000_043: "Daily News"]))
        XCTAssertEqual(try reader.senderContext(chatId: 1009, userIds: [], chatIds: []).chatType, nil)
        for (chat, type) in [(777, "private"), (-1_000_000_000_043, "channel")] as [(Int64, String)] {
            XCTAssertEqual(try reader.senderContext(chatId: chat, userIds: [1001], chatIds: [-42]),
                           SenderContext(chatType: type, userNames: [:], chatTitles: [:]))
        }
    }
}
