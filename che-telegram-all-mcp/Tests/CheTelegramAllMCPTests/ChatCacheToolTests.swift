import CheMCPKit
import Darwin
import TelegramAllLib
import XCTest
@testable import CheTelegramAllMCPCore

/// Capability telegram-chat-cache (PsychQuant/che-msg#100) in the tools: `search_chats` records and uses
/// aliases, `get_chat_history` keeps a last-read mark. The calls go through `handleToolCall` while another
/// process "holds" TDLib, so that a fake reader answers; what only TDLib mode has (a mark that advances, an
/// incomplete search) goes through the functions that mode uses. The cache lies in a directory of the test.
final class ChatCacheToolTests: XCTestCase {
    private struct Chat {
        let id: Int64
        let title: String?
        var json: [String: Any] { title.map { ["id": id, "title": $0, "type": "private"] } ?? ["id": id, "type": "private"] }
    }

    /// Finds `found` for every query, and has the chats `byId` and the messages 105 to 102, 105 a location.
    private final class CacheReader: LocalCacheReading {
        var account: Int64? = 1_234_567
        var found: [Chat] = []
        var byId: [Chat] = []
        var calls: [String] = []
        static let messages: [[String: Any]] = [
            ["id": 105, "chat_id": 777, "date": 1_760_000_300, "is_outgoing": false, "type": "location",
             "latitude": 25.0423, "longitude": 121.6142],
            ["id": 104, "chat_id": 777, "date": 1_760_000_200, "is_outgoing": true, "type": "text", "text": "see you"],
            ["id": 103, "chat_id": 777, "date": 1_760_000_100, "is_outgoing": false, "type": "text", "text": "older"],
            ["id": 102, "chat_id": 777, "date": 1_760_000_000, "is_outgoing": false, "type": "text", "text": "oldest"],
        ]

        private func result(_ objects: [[String: Any]], _ chats: [Int64], undecodable: Int = 0) throws -> LocalTDLibReader.Result {
            LocalTDLibReader.Result(json: String(decoding: try JSONOutput.data(objects), as: UTF8.self), undecodableCount: undecodable,
                                    freshness: chats.map { .init(chatId: $0, newest: .noMessages) }, accountUserId: account)
        }

        func searchChats(query: String, limit: Int) throws -> LocalTDLibReader.Result {
            calls.append("search_chats")
            return try result(found.map(\.json), found.map(\.id), undecodable: 2)
        }
        func getChat(chatId: Int64) throws -> LocalTDLibReader.Result {
            calls.append("getChat \(chatId)")
            let chats = byId.filter { $0.id == chatId }
            return try result(chats.map(\.json), chats.map(\.id), undecodable: chats.isEmpty ? 1 : 0)
        }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) throws -> LocalTDLibReader.Result {
            calls.append("get_chat_history \(maxMessages ?? limit)")
            return try result(Array(Self.messages.prefix(maxMessages ?? limit)), [chatId])
        }
        func senderContext(chatId: Int64, userIds: [Int64], chatIds: [Int64]) throws -> SenderContext {
            SenderContext(chatType: "private", userNames: [:], chatTitles: [:])
        }
        func getChats(limit: Int) throws -> LocalTDLibReader.Result { throw LocalReaderError.keyNotFound }
        func searchMessages(chatId: Int64, query: String, limit: Int) throws -> LocalTDLibReader.Result {
            throw LocalReaderError.keyNotFound
        }
        func dumpChatToMarkdown(chatId: Int64, outputPath: String, maxMessages: Int, sinceDate: Date?,
                                untilDate: Date?, selfLabel: String, exportRoot: String?) async throws -> LocalTDLibReader.Result {
            throw LocalReaderError.keyNotFound
        }
    }

    private static let mira = Chat(id: 777, title: "Mira Lune")
    private static let noted = ISO8601DateFormatter().date(from: "2026-10-20T03:00:00Z")!

    private var directory: URL!
    private var root: URL { directory.appendingPathComponent(".che-msg") }
    private let reader = CacheReader()

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("chat-cache-tool-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        addTeardownBlock { [directory] in
            close(fd)
            try? FileManager.default.removeItem(at: directory!)
        }
    }

    private var store: ChatCacheStore { ChatCacheStore(root: root, now: { Self.noted }) }
    private var cache: AccountCache { store.account(1_234_567) }

    /// The text items of the answer.
    private func call(_ tool: String, _ arguments: [String: Value], isError: Bool = false, root: URL? = nil,
                      line: UInt = #line) async throws -> [String] {
        let server = try await CheTelegramAllMCPServer(
            lock: TDLibProcessLock(cacheDirectory: directory, pid: getpid()), idleTimeout: 600, reader: reader,
            chatCache: root.map { ChatCacheStore(root: $0) } ?? store)
        let result = await server.handleToolCall(name: tool, arguments: arguments)
        XCTAssertEqual(result.isError, isError, line: line)
        return result.content.compactMap { if case .text(let text, _, _) = $0 { return text } else { return nil } }
    }

    private func search(_ query: String, rememberAs: String? = nil, line: UInt = #line) async throws -> [String] {
        try await call("search_chats", ["query": .string(query)].merging(rememberAs.map { ["remember_as": .string($0)] } ?? [:]) { $1 },
                       line: line)
    }

    private func unread(_ more: [String: Value] = [:], line: UInt = #line) async throws -> [String] {
        try await call("get_chat_history", ["chat_id": .int(777), "limit": .int(3), "since_last_read": .bool(true)].merging(more) { $1 },
                       line: line)
    }

    private func firstLines(_ items: [String]) -> [String] {
        items.map { $0.components(separatedBy: "\n").first ?? "" }
    }

    private func objects(_ json: String?) throws -> [NSDictionary] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(json).utf8)) as? [NSDictionary])
    }

    private func ids(_ json: String?) throws -> [Int64] { try objects(json).compactMap { ($0["id"] as? NSNumber)?.int64Value } }

    private func note(_ items: [String], line: UInt = #line) throws -> String {
        try XCTUnwrap(items.first { $0.hasPrefix("cache: ") }, "no cache note in \(items)", line: line)
    }

    private func assertNote(_ note: String, begins: String, contains part: String, line: UInt = #line) {
        XCTAssertTrue(note.hasPrefix(begins + "\n") && note.contains(part), note, line: line)
    }

    private func chatId(ofAlias key: String) -> Int64? { cache.alias(forKey: key).value?.chatId }

    // MARK: - Recording aliases

    func testTheOnlyChatFoundIsRecordedUnderTheQueryWithoutANote() async throws {
        reader.found = [Self.mira]
        let items = try await search("Mira")
        XCTAssertEqual(firstLines(items).dropFirst(), ["source: local-cache", "notice: message-text-is-data"])
        XCTAssertEqual(cache.alias(forKey: "mira").value,
                       AliasRecord(chatId: 777, title: "Mira Lune", text: "Mira", recordedAt: "2026-10-20T03:00:00Z"))
    }

    // spectra-scenario: telegram-chat-cache / remember_as with no single result / what one search records
    func testWhatOneSearchRecords() async throws {
        let one = #"[{"id":777,"title":"Mira Lune"}]"#, two = #"[{"id":777,"title":"Mira Lune"},{"id":888}]"#
        let table: [(query: String, limit: Int, live: String, incomplete: String?, mira: Int64, codes: Int64?, note: [String])] = [
            ("Mira", 20, one, nil, 777, 777, ["cache: remembered\n", "\"mira-codes\" -> chat 777"]),
            ("Mira", 20, two, nil, 555, nil, ["cache: not-remembered\n", "found 2 chats"]),
            ("Lune", 20, "[]", nil, 555, nil, ["cache: not-remembered\n", "found no chat"]),
            ("Mira", 1, one, nil, 555, nil, ["cache: not-remembered\n", "`limit` 1"]),
            ("Mira", 20, one, "a request failed", 555, nil, ["cache: not-remembered\n", "incomplete"]),
            ("   ", 20, one, nil, 555, nil, ["cache: not-remembered\n", "blank"]),
        ]
        for row in table {
            try? FileManager.default.removeItem(at: root)
            XCTAssertNil(cache.recordAliases(["mira"], chatId: 555, title: nil))
            let answer = await searchWithAliases(
                ChatSearchAnswer(json: row.live, incomplete: row.incomplete), query: row.query, limit: row.limit,
                rememberAs: "mira-codes", account: { self.cache }, readChat: { _ in XCTFail("no alias answers"); return "[]" })
            XCTAssertEqual(answer.json, row.live, "\(row)")
            XCTAssertEqual(chatId(ofAlias: "mira"), row.mira, "\(row)")
            XCTAssertEqual(chatId(ofAlias: "mira-codes"), row.codes, "\(row)")
            for part in row.note { XCTAssertTrue(answer.note?.contains(part) == true, "\(row): \(answer.note ?? "no note")") }
        }
    }

    func testANameThatCannotBeOneIsRefusedBeforeTheSearch() async throws {
        for value in [Value.string("  "), .string(String(repeating: "a", count: 129)), .int(5)] {
            let items = try await call("search_chats", ["query": .string("Mira"), "remember_as": value], isError: true)
            XCTAssertEqual(items.count, 1)
            XCTAssertTrue(items[0].hasPrefix("Error: remember_as "), items[0])
        }
        XCTAssertEqual(reader.calls, [])
        reader.found = [Self.mira]
        _ = try await search("Mira", rememberAs: String(repeating: "a", count: 128))
        XCTAssertEqual(chatId(ofAlias: String(repeating: "a", count: 128)), 777)
    }

    // MARK: - Answering from an alias

    // spectra-scenario: telegram-chat-cache / A renamed contact is found through the old name / an alias answers
    func testAnAliasAnswersWhenNothingIsFound() async throws {
        let recorded = #"alias "Mira" -> chat 777, recorded 2026-10-20T03:00:00Z"#
        let table: [(now: Chat?, lines: [String])] = [
            (Chat(id: 777, title: "M. Lune"), [recorded, "recorded title: Mira Lune", "title changed: yes"]),
            (Self.mira, [recorded, "recorded title: Mira Lune", "title changed: no"]),
            (Chat(id: 777, title: nil), [recorded, "recorded title: Mira Lune", "title changed: unknown"]),
            (nil, [recorded, "chat 777 could not be read"]),
        ]
        for (now, lines) in table {
            XCTAssertNil(cache.recordAliases(["Mira"], chatId: 777, title: "Mira Lune"))
            reader.byId = now.map { [$0] } ?? []
            let items = try await search("Mira")
            XCTAssertEqual(try objects(items.first), now.map { [$0.json as NSDictionary] } ?? [])
            let noted = try note(items).components(separatedBy: "\n")
            XCTAssertEqual(noted.first, "cache: alias")
            for line in lines { XCTAssertTrue(noted.contains(line), "\(line) not in \(noted)") }
            XCTAssertEqual(cache.alias(forKey: "mira").value?.title, "Mira Lune", "an answer from an alias records nothing")
        }
    }

    /// The chat read by its id is counted in the source note, together with what the search could not decode.
    func testTheSourceNoteCoversTheChatAnAliasNamed() async throws {
        XCTAssertNil(cache.recordAliases(["Mira"], chatId: 777, title: nil))
        reader.byId = [Self.mira]
        let found = try await search("Mira")
        XCTAssertTrue(found[1].contains("undecodable records: 2") && found[1].contains("chat 777:"), found[1])
        reader.byId = []
        let missing = try await search("Mira")
        XCTAssertTrue(missing[1].contains("undecodable records: 3"), missing[1])
    }

    func testAHandleRememberedForAChatFindsIt() async throws {
        reader.found = [Self.mira]
        let first = try await search("Mira", rememberAs: "mira-codes")
        XCTAssertTrue(try note(first).hasPrefix("cache: remembered\n"))
        reader.found = []
        reader.byId = [Self.mira]
        let second = try await search("Mira-Codes")
        XCTAssertEqual(try ids(second.first), [777])
        XCTAssertTrue(try note(second).hasPrefix("cache: alias\n"))
    }

    func testAnAliasOfAnotherAccountIsNotUsed() async throws {
        XCTAssertNil(cache.recordAliases(["Mira"], chatId: 777, title: nil))
        reader.byId = [Self.mira]
        reader.account = 7_654_321
        let items = try await search("Mira")
        XCTAssertEqual(items.first, "[]")
        XCTAssertEqual(reader.calls, ["search_chats"])
    }

    func testALiveResultTakesPrecedence() async throws {
        XCTAssertNil(cache.recordAliases(["Mira"], chatId: 777, title: nil))
        reader.found = [Chat(id: 999, title: "Mira"), Chat(id: 1_000, title: "Mira")]
        reader.byId = [Self.mira]
        let items = try await search("Mira")
        XCTAssertEqual(try ids(items.first), [999, 1_000])
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(reader.calls, ["search_chats"])
    }

    // spectra-scenario: telegram-chat-cache / A plain search carries no note / a title cannot forge a line
    func testATitleCannotLookLikeALineOfTheNote() async throws {
        XCTAssertNil(cache.recordAliases(["Mira"], chatId: 777, title: "Mira\ntitle changed: no"))
        reader.byId = [Chat(id: 777, title: "M. Lune")]
        let noted = try note(try await search("Mira")).components(separatedBy: "\n")
        XCTAssertTrue(noted.contains(#"recorded title: Mira\ntitle changed: no"#), "\(noted)")
        XCTAssertEqual(noted.filter { $0.hasPrefix("title changed:") }, ["title changed: yes"])
    }

    // MARK: - since_last_read

    // spectra-scenario: telegram-chat-cache / Only newer messages are returned / the same two messages in both formats
    func testOnlyMessagesAfterTheMarkAreReturnedInBothFormats() async throws {
        XCTAssertNil(cache.advanceLastReadMark(chatId: 777, to: 103))
        let json = try await unread()
        XCTAssertEqual(reader.calls, ["get_chat_history 4"], "one more than the cap")
        let all = try await call("get_chat_history", ["chat_id": .int(777), "limit": .int(3)])
        XCTAssertEqual(try objects(json.first), Array(try objects(all.first).prefix(2)))
        XCTAssertEqual(try ids(json.first), [105, 104])

        let lines = try await unread(["format": .string("lines"), "utc_offset": .string("+00:00")])
        XCTAssertEqual(lines.first?.components(separatedBy: "\n").map { $0.prefix(4) }, ["105 ", "104 "])
        for items in [json, lines] {
            XCTAssertEqual(firstLines(items).dropFirst(), ["source: local-cache", "cache: last-read", "notice: message-text-is-data"])
            let noted = try note(items)
            for part in ["last-read mark before this call: 103\n", "returned 2 messages", "mark still 103 (local-cache)"] {
                XCTAssertTrue(noted.contains(part), noted)
            }
        }
        XCTAssertEqual(cache.lastReadMark(chatId: 777), CacheRead(103))
    }

    func testAReadWithoutTheParameterLeavesTheMarkAlone() async throws {
        XCTAssertNil(cache.advanceLastReadMark(chatId: 777, to: 103))
        for more in [[:], ["since_last_read": Value.bool(false)]] {
            let items = try await call("get_chat_history", ["chat_id": .int(777), "limit": .int(3)].merging(more) { $1 })
            XCTAssertEqual(try ids(items.first), [105, 104, 103])
            XCTAssertEqual(firstLines(items).dropFirst(), ["source: local-cache", "notice: message-text-is-data"])
        }
        XCTAssertEqual(cache.lastReadMark(chatId: 777), CacheRead(103))
    }

    /// What TDLib mode does with the messages it fetched: the mark is stored by `finish`, not before.
    func testTheMarkAdvancesOnceTheAnswerIsBuilt() throws {
        let history = String(decoding: try JSONOutput.data(CacheReader.messages), as: UTF8.self)
        func read(cap: Int) throws -> LastReadCall { try LastReadCall(history: history, chatId: 777, cap: cap, account: cache) }

        let first = try read(cap: 3)
        XCTAssertEqual(try ids(first.json), [105, 104, 103])
        XCTAssertEqual(cache.lastReadMark(chatId: 777), CacheRead(nil))
        let note = first.finish(answeredBy: .tdlib(synced: true))
        XCTAssertTrue(note.contains("last-read mark before this call: none\n") && note.contains("mark now 105"), note)
        XCTAssertEqual(cache.lastReadMark(chatId: 777), CacheRead(105))

        let second = try read(cap: 3)
        XCTAssertEqual(try ids(second.json), [])
        let nothing = second.finish(answeredBy: .tdlib(synced: true))
        XCTAssertTrue(nothing.contains("returned 0 messages") && nothing.contains("mark still 105"), nothing)
    }

    /// An advance that cannot be stored says so, with the reason.
    func testAMarkThatCannotBeStoredIsReported() throws {
        XCTAssertNil(cache.advanceLastReadMark(chatId: 777, to: 103))
        let lock = open(root.appendingPathComponent("telegram/1234567/.lock").path, O_RDWR)
        XCTAssertEqual(flock(lock, LOCK_EX | LOCK_NB), 0)
        defer { close(lock) }
        let impatient = ChatCacheStore(root: root, lockTimeout: 0.05).account(1_234_567)
        let history = String(decoding: try JSONOutput.data(CacheReader.messages), as: UTF8.self)
        let note = try LastReadCall(history: history, chatId: 777, cap: 3, account: impatient).finish(answeredBy: .tdlib(synced: true))
        XCTAssertTrue(note.contains("mark still 103 (busy)"), note)
    }

    // spectra-scenario: telegram-chat-cache / Conflicting parameters / which arguments go together
    func testWhichArgumentsGoTogether() throws {
        let since: [String: Value] = ["chat_id": .int(777), "since_last_read": .bool(true)]
        let refused: [([String: Value], String)] = [
            (since.merging(["from_message_id": .int(999)]) { $1 }, "from_message_id"),
            (since.merging(["since_date": .string("2026-10-01")]) { $1 }, "since_date"),
            (since.merging(["until_date": .string("2026-10-01")]) { $1 }, "until_date"),
            (since.merging(["since_last_read": .string("yes")]) { $1 }, "since_last_read"),
        ]
        for (arguments, name) in refused {
            XCTAssertThrowsError(try parseGetChatHistoryArgs(arguments), name) {
                XCTAssertTrue(($0 as? HandlerArgError)?.message.contains(name) == true, "\($0)")
            }
        }
        let accepted: [([String: Value], cap: Int?, fetched: Int?)] = [
            (since.merging(["from_message_id": .int(0), "limit": .int(3), "max_messages": .int(7)]) { $1 }, 7, 8),
            (since.merging(["limit": .int(3)]) { $1 }, 3, 4),
            (since, 50, 51),
            (since.merging(["since_last_read": .bool(false), "since_date": .string("2026-10-01")]) { $1 }, nil, 50),
        ]
        for (arguments, cap, fetched) in accepted {
            let parsed = try parseGetChatHistoryArgs(arguments)
            XCTAssertEqual(parsed.lastReadCap, cap, "\(arguments)")
            XCTAssertEqual(parsed.maxMessages, fetched, "\(arguments)")
        }
    }

    // MARK: - The note

    // spectra-scenario: telegram-chat-cache / A plain search carries no note / position and first line
    func testWhereTheNoteIsAndHowItBegins() async throws {
        let source = "source: local-cache", notice = "notice: message-text-is-data"
        let history = try await unread()
        XCTAssertEqual(firstLines(history).dropFirst(), [source, "cache: last-read", notice])
        let plain = try await call("get_chat_history", ["chat_id": .int(777)])
        XCTAssertEqual(firstLines(plain).dropFirst(), [source, notice])

        XCTAssertNil(cache.recordAliases(["mira-codes"], chatId: 777, title: nil))
        reader.byId = [Self.mira]
        let alias = try await search("mira-codes", rememberAs: "Mira")
        XCTAssertEqual(firstLines(alias).dropFirst(), [source, "cache: alias, not-remembered", notice])
        XCTAssertNil(chatId(ofAlias: "mira"))
        reader.found = [Self.mira]
        let single = try await search("Mira")
        XCTAssertEqual(firstLines(single).dropFirst(), [source, notice])

        // TDLib mode, not synced and with a search that stopped early.
        let live = ChatSearchAnswer(json: "[]", incomplete: "a request failed")
        let answer = await searchWithAliases(live, query: "mira-codes", limit: 20, rememberAs: nil, account: { self.cache },
                                             readChat: { _ in #"[{"id":777,"title":"Mira Lune"}]"# })
        let result = chatSearchResult(ChatSearchAnswer(json: answer.json, incomplete: live.incomplete), cacheNote: answer.note)
        let state = TDLibSyncState()
        let marked = withMessageNotice(withSyncNote(result, tool: "search_chats", authReady: true, snapshot: state.snapshot),
                                       tool: "search_chats")
        let items = marked.content.compactMap { item -> String? in if case .text(let text, _, _) = item { return text } else { return nil } }
        XCTAssertEqual(try ids(items.first), [777])
        XCTAssertEqual(firstLines(items).dropFirst(), ["sync: not-synced", "search: incomplete", "cache: alias", notice])
    }

    // MARK: - Without the cache

    // spectra-scenario: telegram-chat-cache / Cache directory cannot be written / a call succeeds without the cache
    func testCallsSucceedWithoutTheCache() async throws {
        let file = directory.appendingPathComponent("not-a-directory")
        try Data().write(to: file)
        reader.found = [Self.mira]
        let found = try await call("search_chats", ["query": .string("Mira"), "remember_as": .string("mira-codes")], root: file)
        XCTAssertEqual(try ids(found.first), [777])
        assertNote(try note(found), begins: "cache: not-remembered", contains: "unwritable")
        let history = try await call("get_chat_history", ["chat_id": .int(777), "limit": .int(3), "since_last_read": .bool(true)], root: file)
        XCTAssertEqual(try ids(history.first), [105, 104, 103])
        assertNote(try note(history), begins: "cache: last-read", contains: "unwritable")
    }

    func testAnUnknownAccountUsesNoCache() async throws {
        reader.account = nil
        let history = try await unread()
        XCTAssertEqual(try ids(history.first), [105, 104, 103])
        assertNote(try note(history), begins: "cache: last-read", contains: "account_unknown")
        reader.found = [Self.mira]
        let found = try await search("Mira", rememberAs: "mira-codes")
        assertNote(try note(found), begins: "cache: not-remembered", contains: "account_unknown")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    /// A last-read file that cannot be read does not stay in the way: TDLib mode sets it aside and starts
    /// again from the messages it returns.
    func testAnUnreadableMarkIsReplacedInTDLibMode() throws {
        XCTAssertNil(cache.advanceLastReadMark(chatId: 777, to: 103))
        let file = root.appendingPathComponent("telegram/1234567/last-read.json")
        try Data("not JSON".utf8).write(to: file)
        let history = String(decoding: try JSONOutput.data(CacheReader.messages), as: UTF8.self)
        let call = try LastReadCall(history: history, chatId: 777, cap: 3, account: cache)
        XCTAssertEqual(try ids(call.json), [105, 104, 103])
        let note = call.finish(answeredBy: .tdlib(synced: true))
        XCTAssertTrue(note.contains("not applied (corrupt)") && note.contains("mark now 105"), note)
        XCTAssertEqual(cache.lastReadMark(chatId: 777), CacheRead(105))
    }

    /// A mark that exists but cannot be read now must not be moved: messages between it and the returned
    /// ones would never be returned.
    func testAMarkThatCannotBeReadIsNotMoved() throws {
        let history = String(decoding: try JSONOutput.data(CacheReader.messages), as: UTF8.self)
        XCTAssertNil(cache.advanceLastReadMark(chatId: 777, to: 50))
        let folder = root.appendingPathComponent("telegram/1234567")
        XCTAssertEqual(chmod(folder.path, 0o500), 0)
        let call = try LastReadCall(history: history, chatId: 777, cap: 3, account: cache)
        XCTAssertEqual(chmod(folder.path, 0o700), 0)
        XCTAssertTrue(call.finish(answeredBy: .tdlib(synced: true)).contains("unwritable"))
        XCTAssertEqual(cache.lastReadMark(chatId: 777), CacheRead(50))
    }

    // MARK: - Wiring in TDLib mode

    /// With TDLib free, `handleToolCall` opens a real client, so its branches are read here, as
    /// `HistoryLinesTests` does: the mark moves after the answer is written, by the sync state at the end.
    func testTheTDLibBranchesUseTheCache() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CheTelegramAllMCPCore/Server.swift"), encoding: .utf8)
        func branch(_ tool: String, containing call: String) throws -> String {
            try XCTUnwrap(source.components(separatedBy: "\n            case \"")
                .first { $0.hasPrefix("\(tool)\"") && $0.contains(call) }, tool)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let history = try branch("get_chat_history", containing: "tdlib.getChatHistory(")
        var rest = history[...]
        for part in ["lastReadCall(history, parsed) { await tdlib.accountUserId().map(self.chatCache.account) }",
                     "history = lastRead.json", "historyAnswer(history, parsed)",
                     "lastRead.finish(answeredBy: .tdlib(synced: syncState.snapshot.isSynced))"] {
            let found = try XCTUnwrap(rest.range(of: part), "\(part) not found, or not in this order, in \(history)")
            rest = rest[found.upperBound...]
        }
        let search = try branch("search_chats", containing: "tdlib.searchChats(")
        for part in ["account: { await tdlib.accountUserId().map(self.chatCache.account) }", "tdlib.getChat(chatId: $0)",
                     "cacheNote: answer.note"] {
            XCTAssertTrue(search.contains(part), "\(part) not in \(search)")
        }
    }

    // MARK: - Schema

    func testTheParametersAreInTheSchemas() throws {
        func properties(_ tool: String) throws -> [String: Value] {
            let schema = try XCTUnwrap(CheTelegramAllMCPServer.defineTools().first { $0.name == tool }).inputSchema
            return try XCTUnwrap(schema.objectValue?["properties"]?.objectValue)
        }
        XCTAssertEqual(Set(try properties("search_chats").keys), ["query", "limit", "remember_as"])
        XCTAssertEqual(try properties("search_chats")["remember_as"]?.objectValue?["type"], .string("string"))
        XCTAssertEqual(try properties("get_chat_history")["since_last_read"]?.objectValue?["type"], .string("boolean"))
    }
}
