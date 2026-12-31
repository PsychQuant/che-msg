import Darwin
import CheMCPKit
import XCTest
import TelegramAllLib
@testable import CheTelegramAllMCPCore

/// Covers "Tool routing while TDLib is held by another process"
/// (telegram-tdlib-lifecycle) and "Reader marks its results as coming from the
/// local cache" (telegram-local-reader); PsychQuant/che-msg#58, task 4.3.
///
/// Another process is played by a second open file description holding the
/// flock in a private cache directory, with PID 4242 recorded as its owner.
final class ToolRoutingTests: XCTestCase {
    private final class FakeReader: LocalCacheReading, @unchecked Sendable {
        var calls: [String] = []
        /// The `exportRoot` each `dump_chat_to_markdown` call received (#21).
        var dumpExportRoots: [String?] = []
        var error: Error?
        var result = LocalTDLibReader.Result(
            json: #"[{"id":777}]"#, undecodableCount: 1,
            freshness: [.init(chatId: 777, newest: .date(1_777_507_200)), .init(chatId: 888, newest: .noMessages)])

        private func answer(_ call: String) throws -> LocalTDLibReader.Result {
            calls.append(call)
            if let error { throw error }
            return result
        }

        func getChats(limit: Int) throws -> LocalTDLibReader.Result { try answer("get_chats") }
        func searchChats(query: String, limit: Int) throws -> LocalTDLibReader.Result { try answer("search_chats") }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) throws -> LocalTDLibReader.Result { try answer("get_chat_history") }
        func searchMessages(chatId: Int64, query: String, limit: Int) throws -> LocalTDLibReader.Result { try answer("search_messages") }
        func getChat(chatId: Int64) throws -> LocalTDLibReader.Result { try answer("getChat \(chatId)") }
        func senderContext(chatId: Int64, userIds: [Int64], chatIds: [Int64]) throws -> SenderContext {
            calls.append("senderContext \(chatId) \(userIds) \(chatIds)")
            if let error { throw error }
            return SenderContext(chatType: "basic_group", userNames: [1001: "Ada Lovelace"], chatTitles: [:])
        }
        func dumpChatToMarkdown(chatId: Int64, outputPath: String, maxMessages: Int, sinceDate: Date?,
                                untilDate: Date?, selfLabel: String, exportRoot: String?) async throws -> LocalTDLibReader.Result {
            dumpExportRoots.append(exportRoot)
            return try answer("dump_chat_to_markdown")
        }
    }

    private static let readerTools = ["get_chats", "search_chats", "get_chat_history", "search_messages", "dump_chat_to_markdown"]
    private static let unsupportedTools = ["get_me", "get_user", "get_contacts", "get_chat", "get_chat_members"]
    /// Answered from the local cache too, but with a manifest rather than the reader's JSON (#69).
    private static let archiveTool = "archive_chat_to_markdown"

    private var cache: URL!
    private let reader = FakeReader()

    override func setUpWithError() throws {
        cache = FileManager.default.temporaryDirectory.appendingPathComponent("routing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        addTeardownBlock { [cache] in try? FileManager.default.removeItem(at: cache!) }
    }

    /// Holds the TDLib flock as another process would, recording `pid` as owner.
    private func holdTDLib(asPid pid: Int32?) throws {
        let fd = open(cache.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        addTeardownBlock { close(fd) }
        if let pid {
            try "\(pid)\n".write(to: cache.appendingPathComponent("che-telegram-all-mcp.tdlib.owner"), atomically: true, encoding: .utf8)
        }
    }

    private func makeServer(reader: LocalCacheReading? = nil, exportRoot: String? = nil) async throws -> CheTelegramAllMCPServer {
        try await CheTelegramAllMCPServer(lock: TDLibProcessLock(cacheDirectory: cache, pid: getpid()),
                                          idleTimeout: 600, reader: reader ?? self.reader,
                                          chatCache: ChatCacheStore(root: cache.appendingPathComponent(".che-msg")), exportRoot: exportRoot)
    }

    /// Arguments that pass each tool's argument checks.
    private func arguments(for tool: String) -> [String: Value] {
        switch tool {
        case "search_chats": return ["query": .string("a")]
        case "get_chat_history", "get_chat", "get_chat_members": return ["chat_id": .int(777)]
        case "search_messages": return ["chat_id": .int(777), "query": .string("a")]
        case "dump_chat_to_markdown":
            return ["chat_id": .int(777), "output_path": .string(cache.appendingPathComponent("chat.md").path)]
        case "get_user": return ["user_id": .int(1001)]
        case "send_document", "send_photo": return ["chat_id": .int(777), "paths": .array([.string("/etc/hosts")])]
        default: return [:]
        }
    }

    private func texts(_ result: CallTool.Result) -> [String] {
        result.content.compactMap { if case .text(let text, _, _) = $0 { return text } else { return nil } }
    }

    private func json(_ result: CallTool.Result) throws -> [String: Any] {
        let items = texts(result)
        XCTAssertEqual(items.count, 1)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data((items.first ?? "").utf8)) as? [String: Any])
    }

    // MARK: - Routing table

    /// Scenario "Supported read tool while TDLib is held elsewhere".
    func testReaderToolsAreAnsweredFromTheLocalCache() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        for tool in Self.readerTools {
            let result = await server.handleToolCall(name: tool, arguments: arguments(for: tool))
            XCTAssertEqual(result.isError, false, tool)
            let items = texts(result)
            // The notice of the tools that return message text comes last (#151).
            let marked = MessageNoticeTests.marked.contains(tool)
            guard items.count == (marked ? 3 : 2) else { XCTFail("\(tool): \(items)"); continue }
            XCTAssertEqual(items.first, #"[{"id":777}]"#, tool)
            XCTAssertTrue(items[1].contains("source: local-cache"), tool)
            XCTAssertTrue(items[1].contains("4242"), tool)
            if marked { XCTAssertEqual(items.last, MessageNoticeTests.notice, tool) }
            XCTAssertFalse(items.contains { $0.hasPrefix("sync:") }, "local-cache answers carry no sync note (#63): \(tool)")
        }
        XCTAssertEqual(reader.calls, Self.readerTools)
        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen, "no TDLib client may be created while another process holds TDLib")
    }

    /// Scenario "Chat history as lines from the local cache" (telegram-local-reader, #100): only the
    /// first item changes; the source note stays second and the notice last.
    func testLinesKeepTheSourceNoteAndTheNotice() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        reader.result = LocalTDLibReader.Result(
            json: #"[{"id":1,"date":1760000000,"is_outgoing":false,"type":"text","text":"hi","sender":{"type":"user","user_id":1001}}]"#,
            undecodableCount: 1, freshness: [.init(chatId: -42, newest: .date(1_760_000_000))])
        let args: [String: Value] = ["chat_id": .int(-42)]
        let json = texts(await server.handleToolCall(name: "get_chat_history", arguments: args))
        XCTAssertEqual(reader.calls, ["get_chat_history"], "json looks nobody up")
        let lines = texts(await server.handleToolCall(
            name: "get_chat_history",
            arguments: args.merging(["format": .string("lines"), "utc_offset": .string("+08:00")]) { $1 }))
        XCTAssertEqual(reader.calls, ["get_chat_history", "get_chat_history", "senderContext -42 [1001] []"])
        XCTAssertEqual(lines.first, """
            senders: {"Ada Lovelace":1001}
            1 2025-10-09T16:53:20+08:00 in Ada Lovelace: hi
            """)
        XCTAssertEqual(json.count, 3)
        XCTAssertEqual(lines.dropFirst(), json.dropFirst())
        XCTAssertTrue(lines[1].contains("source: local-cache"), lines[1])
        XCTAssertEqual(lines.last, MessageNoticeTests.notice)
    }

    /// Scenario "Another session holds TDLib" (telegram-chat-archive, #69).
    func testArchiveIsAnsweredFromTheLocalCache() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let result = await server.handleToolCall(name: Self.archiveTool, arguments: [
            "chat_id": .int(777), "output_dir": .string(cache.appendingPathComponent("archive").path),
        ])
        XCTAssertEqual(result.isError, false, "\(texts(result))")
        let items = texts(result)
        XCTAssertEqual(items.count, 2)
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data((items.first ?? "").utf8)) as? [String: Any])
        XCTAssertEqual(manifest["source"] as? String, "local-cache")
        XCTAssertEqual(manifest["bookmark_safe"] as? Bool, false)
        XCTAssertTrue(items.last?.contains("source: local-cache") == true)
        XCTAssertTrue(items.last?.contains("4242") == true)
        XCTAssertTrue(reader.calls.allSatisfy { $0 == "get_chat_history" } && !reader.calls.isEmpty, "\(reader.calls)")
        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen, "no TDLib client may be created while another process holds TDLib")
    }

    /// Scenario "Unsupported read tool while TDLib is held elsewhere".
    func testUnsupportedReadToolsReportLocalReaderUnsupported() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        for tool in Self.unsupportedTools {
            let result = await server.handleToolCall(name: tool, arguments: arguments(for: tool))
            XCTAssertEqual(result.isError, true, tool)
            let payload = try json(result)
            XCTAssertEqual(payload["type"] as? String, "local_reader_unsupported", tool)
            XCTAssertEqual(payload["tool"] as? String, tool)
            XCTAssertNotNil(payload["message"] as? String, tool)
        }
        XCTAssertTrue(reader.calls.isEmpty)
    }

    /// Scenario "Write tool while TDLib is held elsewhere", for every tool the
    /// table does not send to the reader or mark unsupported.
    func testEveryOtherToolReportsTDLibInUse() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let others = CheTelegramAllMCPServer.defineTools().map(\.name)
            .filter { !Self.readerTools.contains($0) && !Self.unsupportedTools.contains($0) && $0 != Self.archiveTool }
        XCTAssertEqual(others.count, 21)
        XCTAssertTrue(others.contains("download_message_media"), "media downloads need TDLib (#69)")
        for tool in others {
            let result = await server.handleToolCall(name: tool, arguments: arguments(for: tool))
            XCTAssertEqual(result.isError, true, tool)
            let payload = try json(result)
            XCTAssertEqual(payload["type"] as? String, "tdlib_in_use", tool)
            XCTAssertEqual((payload["lock_holder_pid"] as? NSNumber)?.int32Value, 4242, tool)
            XCTAssertNotNil(payload["message"] as? String, tool)
        }
        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen)
    }

    // spec-example: telegram-file-sending / Held TDLib refuses send_document and send_photo
    func testHeldTDLibRefusesSendDocumentAndSendPhoto() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        for tool in ["send_document", "send_photo"] {
            let result = await server.handleToolCall(
                name: tool, arguments: ["chat_id": .int(777), "paths": .array([.string("/etc/hosts")])])
            XCTAssertEqual(result.isError, true, tool)
            XCTAssertEqual(try json(result)["type"] as? String, "tdlib_in_use", tool)
        }
    }

    /// The holder can be a session or a telegram-all command (#61), and a
    /// session may never go idle; the message says how each releases TDLib.
    func testTheInUseMessageSaysHowEachKindOfHolderReleasesTDLib() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let payload = try json(await server.handleToolCall(name: "send_message", arguments: [:]))
        XCTAssertEqual(payload["message"] as? String,
                       "TDLib is in use by another process (PID 4242), so this tool cannot run now. "
                       + "Try again once it has released TDLib: a telegram-all command releases it when it finishes; "
                       + "a Claude Code session using telegram-all releases it when the session ends, and can release "
                       + "it earlier, once it has had no calls for its idle timeout (CHE_TELEGRAM_ALL_IDLE_TIMEOUT, "
                       + "600 seconds by default; 0 means never).")
    }

    func testUnknownHolderIsReportedAsNull() async throws {
        try holdTDLib(asPid: nil)
        let server = try await makeServer()
        let payload = try json(await server.handleToolCall(name: "send_message", arguments: [:]))
        XCTAssertEqual(payload["type"] as? String, "tdlib_in_use")
        XCTAssertTrue(payload["lock_holder_pid"] is NSNull)
    }

    // MARK: - Reader failures and arguments

    func testReaderThatCannotReadTheCacheReportsLocalReaderUnavailable() async throws {
        try holdTDLib(asPid: 4242)
        let cases: [(LocalReaderError, String)] = [
            (.unsupportedTDLibVersion("db.sqlite user_version 13"), "unsupported_tdlib_version"),
            (.keyNotFound, "key_not_found"),
            (.databaseUnreadable("disk I/O error"), "database_unreadable"),
            (.notAuthenticated, "not_authenticated"),
        ]
        let server = try await makeServer()
        for (error, reason) in cases {
            reader.error = error
            let result = await server.handleToolCall(name: "get_chat_history", arguments: arguments(for: "get_chat_history"))
            XCTAssertEqual(result.isError, true, reason)
            let payload = try json(result)
            XCTAssertEqual(payload["type"] as? String, "local_reader_unavailable", reason)
            XCTAssertEqual(payload["reason"] as? String, reason)
            XCTAssertNotNil(payload["message"] as? String, reason)
        }
    }

    func testReaderToolArgumentsAreCheckedAsInTDLibMode() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let result = await server.handleToolCall(name: "get_chat_history", arguments: [:])
        XCTAssertEqual(result.isError, true)
        XCTAssertTrue(reader.calls.isEmpty)
    }

    /// The argument error's text reaches the caller, not just `isError` (#27):
    /// each case fails if the error arm returns any other message.
    func testArgumentErrorsCarryTheirMessage() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let output = Value.string(cache.appendingPathComponent("chat.md").path)
        let cases: [(tool: String, args: [String: Value], expected: String)] = [
            ("get_chat_history", [:], "Error: chat_id is required"),
            ("dump_chat_to_markdown", ["chat_id": .int(777)], "Error: output_path is required"),
            ("get_chat_history", ["chat_id": .int(777), "since_date": .string("2026/04/17")],
             "Error: Date format invalid: expected YYYY-MM-DD, got \"2026/04/17\""),
            ("search_messages", ["query": .string("a")], "Error: chat_id is required"),
            ("get_chat_history", ["chat_id": .int(777), "format": .string("csv")], "Error: format must be json or lines; got \"csv\""),
            ("get_chat_history", ["chat_id": .int(777), "utc_offset": .string("+08:00")],
             "Error: utc_offset is used only with format lines"),
        ]
        for c in cases {
            let result = await server.handleToolCall(name: c.tool, arguments: c.args)
            XCTAssertEqual(result.isError, true, c.expected)
            XCTAssertEqual(texts(result), [c.expected])
        }
        let tooMany = await server.handleToolCall(name: "dump_chat_to_markdown",
                                                  arguments: ["chat_id": .int(777), "output_path": output,
                                                              "max_messages": .int(10_001)])
        XCTAssertEqual(tooMany.isError, true)
        XCTAssertEqual(texts(tooMany).count, 1)
        XCTAssertTrue(texts(tooMany).first?.hasPrefix("Error: max_messages exceeds") == true, "\(texts(tooMany))")
        XCTAssertTrue(reader.calls.isEmpty, "\(reader.calls)")
    }

    // MARK: - Arguments checked before TDLib opens (#27, option B)

    /// A bad argument is reported without opening TDLib: the check runs
    /// before `beginCall()`, so it holds no lock and waits for no login.
    func testBadArgumentsAreReportedBeforeTDLibOpens() {
        let output = Value.string(cache.appendingPathComponent("chat.md").path)
        let cases: [(tool: String, args: [String: Value], expected: String)] = [
            ("get_chat_history", [:], "Error: chat_id is required"),
            ("get_chat_history", ["chat_id": .int(777), "until_date": .string("17-04-2026")],
             "Error: Date format invalid: expected YYYY-MM-DD, got \"17-04-2026\""),
            ("get_chat_history", ["chat_id": .int(777), "format": .string("csv")], "Error: format must be json or lines; got \"csv\""),
            ("dump_chat_to_markdown", ["chat_id": .int(777)], "Error: output_path is required"),
            ("dump_chat_to_markdown", ["output_path": output], "Error: chat_id is required"),
            ("send_document", ["chat_id": .int(777)],
             "Error: paths is required: an array of 1 or more absolute file paths"),
            ("send_photo", ["chat_id": .int(777), "paths": .array([.string("/tmp/a.png")]), "timeout_seconds": .int(0)],
             "Error: timeout_seconds must be between 1 and 1800; got 0"),
        ]
        for c in cases {
            let result = preflightArgumentError(name: c.tool, arguments: c.args)
            XCTAssertEqual(result?.isError, true, c.expected)
            XCTAssertEqual(result.map(texts), [c.expected])
        }
        XCTAssertNil(preflightArgumentError(name: "get_chat_history", arguments: arguments(for: "get_chat_history")))
        XCTAssertNil(preflightArgumentError(name: "dump_chat_to_markdown", arguments: arguments(for: "dump_chat_to_markdown")))
        // Other tools keep their checks where they are.
        XCTAssertNil(preflightArgumentError(name: "search_messages", arguments: [:]))
    }

    /// handleToolCall runs that check before it opens TDLib. A test cannot
    /// drive this through handleToolCall: with TDLib free, beginCall() opens
    /// a real TDLib client.
    func testHandleToolCallChecksArgumentsBeforeOpeningTDLib() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CheTelegramAllMCPCore/Server.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "func handleToolCall(name: String"))
        let body = source[start.upperBound...]
        let check = try XCTUnwrap(body.range(of: "preflightArgumentError(name: name, arguments: args)"))
        let open = try XCTUnwrap(body.range(of: "lifecycle.beginCall()"))
        XCTAssertLessThan(check.lowerBound, open.lowerBound)
    }

    private struct NotOpened: LocalizedError {
        var errorDescription: String? { "test: TDLib was not opened" }
    }

    /// The same check driven through handleToolCall with TDLib free: the
    /// server's open function is replaced by one that counts and throws, so
    /// no real TDLib is opened. A bad argument never reaches it; good
    /// arguments do (#27 verify: the source-order test alone let a call that
    /// discards the check's result pass).
    func testBadArgumentsNeverOpenTDLib() async throws {
        let opens = OpenCounter()
        let server = try await CheTelegramAllMCPServer(
            lock: TDLibProcessLock(cacheDirectory: cache, pid: getpid()), idleTimeout: 600, reader: reader,
            chatCache: ChatCacheStore(root: cache.appendingPathComponent(".che-msg")),
            openTDLib: { await opens.increment(); throw NotOpened() })
        let bad = await server.handleToolCall(name: "get_chat_history", arguments: [:])
        XCTAssertEqual(texts(bad), ["Error: chat_id is required"])
        let badDump = await server.handleToolCall(name: "dump_chat_to_markdown", arguments: ["chat_id": Value.int(777)])
        XCTAssertEqual(texts(badDump), ["Error: output_path is required"])
        let count = await opens.value
        XCTAssertEqual(count, 0)
        let good = await server.handleToolCall(name: "get_chat_history", arguments: arguments(for: "get_chat_history"))
        XCTAssertEqual(good.isError, true)
        XCTAssertEqual(texts(good), ["Error: test: TDLib was not opened"])
        let after = await opens.value
        XCTAssertEqual(after, 1)
    }

    private actor OpenCounter {
        private(set) var value = 0
        func increment() { value += 1 }
    }

    // MARK: - dump_chat_to_markdown output_path (#21)

    /// The root the server was given is the one the reader's dump receives.
    func testDumpPassesTheServersExportRootToTheReader() async throws {
        try holdTDLib(asPid: 4242)
        let root = cache.path
        for configured in [root, nil] as [String?] {
            let server = try await makeServer(exportRoot: configured)
            let result = await server.handleToolCall(name: "dump_chat_to_markdown", arguments: arguments(for: "dump_chat_to_markdown"))
            XCTAssertEqual(result.isError, false, "\(texts(result))")
        }
        XCTAssertEqual(reader.dumpExportRoots, [root, nil])
    }

    /// Scenarios "Relative path refused", "Traversal component refused" and
    /// "Non-Markdown target refused" while another process holds TDLib: the
    /// reader is never called.
    func testDumpOutputPathRulesApplyWhileTDLibIsHeld() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let cases = [
            ("chat.md", "Error: output_path must be an absolute path; got \"chat.md\""),
            ("/tmp/../x.md", "Error: output_path must not contain '..' components; got \"/tmp/../x.md\""),
            ("/Users/me/.zshrc", "Error: output_path must end in .md; got \"/Users/me/.zshrc\""),
        ]
        for (path, expected) in cases {
            let result = await server.handleToolCall(name: "dump_chat_to_markdown",
                                                     arguments: ["chat_id": .int(777), "output_path": .string(path)])
            XCTAssertEqual(result.isError, true, path)
            XCTAssertEqual(texts(result), [expected])
        }
        XCTAssertTrue(reader.calls.isEmpty, "\(reader.calls)")
    }

    /// Scenario "Local-cache dump honours the export root", through the real
    /// reader: the error names the path and the root, and comes before the
    /// cache (here one that cannot be opened) is read.
    func testLocalCacheDumpOutsideTheExportRootIsAnError() async throws {
        try holdTDLib(asPid: 4242)
        let root = cache.appendingPathComponent("exports")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let server = try await makeServer(reader: LocalTDLibReader(directory: "/nonexistent"), exportRoot: root.path)
        let outside = cache.appendingPathComponent("chat.md").path
        let result = await server.handleToolCall(name: "dump_chat_to_markdown",
                                                 arguments: ["chat_id": .int(777), "output_path": .string(outside)])
        XCTAssertEqual(result.isError, true)
        // The temporary paths are long enough that errorResultFromParse's
        // 256-character cap cuts the path at the end; the full text is pinned
        // in MarkdownExporterContractTests.
        let items = texts(result)
        XCTAssertEqual(items.count, 1)
        let expected = "Error: Output path is outside CHE_TELEGRAM_ALL_EXPORT_ROOT (\(root.path)) or could not be resolved: \(outside)"
        let shown = items.first ?? ""
        XCTAssertTrue(shown == expected || (shown.hasSuffix("...(truncated)")
                                            && expected.hasPrefix(String(shown.dropLast("...(truncated)".count)))), shown)
        XCTAssertTrue(shown.contains("(\(root.path))"), shown)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside))
    }

    /// Stands in for TDLib in `dumpInTDLibMode` (#21).
    private final class RecordingSource: MarkdownExportSource {
        var calls = 0
        func getChat(chatId: Int64) async throws -> String { calls += 1; return #"{"title":"T"}"# }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) async throws -> String { calls += 1; return "[]" }
        func getUser(userId: Int64) async throws -> String { calls += 1; return "{}" }
    }

    /// TDLib mode gets the root the server was given: outside it is refused
    /// before TDLib is asked anything, inside it is written.
    func testTDLibModeDumpUsesTheServersExportRoot() async throws {
        let root = cache.appendingPathComponent("exports")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let server = try await makeServer(exportRoot: root.path)
        let source = RecordingSource()

        let outside = cache.appendingPathComponent("chat.md").path
        let refused = try parseDumpChatToMarkdownArgs(["chat_id": .int(777), "output_path": .string(outside)])
        do {
            _ = try await server.dumpInTDLibMode(refused, source: source)
            XCTFail("a path outside the export root must be refused")
        } catch MarkdownExporter.ExportError.outsideExportRoot(_, let configured) {
            XCTAssertEqual(configured, root.path)
        }
        XCTAssertEqual(source.calls, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside))

        let inside = root.appendingPathComponent("chat.md").path
        _ = try await server.dumpInTDLibMode(
            try parseDumpChatToMarkdownArgs(["chat_id": .int(777), "output_path": .string(inside)]), source: source)
        XCTAssertTrue(FileManager.default.fileExists(atPath: inside))
    }

    /// Claude Code loads `.md` files under `.claude` as instructions, so a dump of other people's
    /// messages is not written there (#151): with and without an export root, in TDLib mode and from the
    /// local cache, before either is read. Every parent directory exists, so no other check refuses them.
    // spectra-scenario: telegram-history-export / Dump path inside a .claude directory / which dump paths are refused
    func testDumpInsideAClaudeDirectoryIsRefused() async throws {
        let fm = FileManager.default
        let base = cache.appendingPathComponent("dumps")
        for directory in ["project/.claude/rules", "other/.Claude/rules", "project/.claude-notes", "project/claude"] {
            try fm.createDirectory(at: base.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        try fm.createSymbolicLink(at: base.appendingPathComponent("link"),
                                  withDestinationURL: base.appendingPathComponent("project/.claude/rules"))
        try Data("mine".utf8).write(to: base.appendingPathComponent("project/.claude/rules/kept.md"))
        let rows: [(output: String, refused: Bool)] = [
            ("project/.claude/x.md", true), ("project/.claude/rules/x.md", true), ("project/.claude/rules/kept.md", true),
            ("other/.Claude/rules/x.md", true), ("link/x.md", true),
            ("project/x.md", false), ("project/.claude-notes/x.md", false), ("project/claude/x.md", false),
        ]
        try holdTDLib(asPid: 4242)
        for root in [nil, base.path] {
            // This cache cannot be opened: a refusal has to come before it is read.
            let held = try await makeServer(reader: LocalTDLibReader(directory: "/nonexistent"), exportRoot: root)
            for (output, refused) in rows {
                let label = "\(output), root \(root ?? "unset")"
                let args: [String: Value] = ["chat_id": .int(777),
                                             "output_path": .string(base.appendingPathComponent(output).path)]
                let before = try XCTUnwrap(fm.subpaths(atPath: base.path))
                let source = RecordingSource()
                var tdlibError: String?
                do {
                    _ = try await held.dumpInTDLibMode(try parseDumpChatToMarkdownArgs(args), source: source)
                } catch { tdlibError = texts(errorResultFromParse(error)).joined() }
                let fromCache = await held.handleToolCall(name: "dump_chat_to_markdown", arguments: args)

                guard refused else {
                    XCTAssertNil(tdlibError, label)
                    XCTAssertTrue(fm.fileExists(atPath: base.appendingPathComponent(output).path), label)
                    XCTAssertTrue(texts(fromCache).joined().contains("local_reader_unavailable"), "\(label): reaches the cache")
                    continue
                }
                XCTAssertEqual(fromCache.isError, true, label)
                for shown in [tdlibError ?? "no error", texts(fromCache).joined()] {
                    for words in ["Output path", ".claude directory", "instructions", "nothing was written"] {
                        XCTAssertTrue(shown.contains(words), "\(label), \(words): \(shown)")
                    }
                }
                XCTAssertEqual(source.calls, 0, "refused before Telegram is asked: \(label)")
                XCTAssertEqual(try XCTUnwrap(fm.subpaths(atPath: base.path)), before, label)
            }
        }
        XCTAssertEqual(try String(contentsOf: base.appendingPathComponent("project/.claude/rules/kept.md"), encoding: .utf8), "mine")
    }

    /// A dump is not written over, or as, a file agents load as instructions wherever it lies (#151): in
    /// TDLib mode and from the local cache, with and without an export root, before either is read.
    // spectra-scenario: telegram-history-export / Dump path names an agent instruction file / which file names are refused
    func testDumpToAnAgentInstructionFileIsRefused() async throws {
        let fm = FileManager.default
        let base = cache.appendingPathComponent("dumps")
        for directory in ["project", "kept", "notes/CLAUDE.md"] {
            try fm.createDirectory(at: base.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        try Data("mine".utf8).write(to: base.appendingPathComponent("kept/CLAUDE.md"))
        try fm.createSymbolicLink(at: base.appendingPathComponent("project/chat.md"),
                                  withDestinationURL: base.appendingPathComponent("kept/CLAUDE.md"))
        let rows: [(output: String, refused: Bool)] = [
            ("project/CLAUDE.md", true), ("project/CLAUDE.local.md", true), ("project/AGENTS.md", true),
            ("project/GEMINI.md", true), ("project/claude.md", true), ("project/Agents.md", true),
            // U+017F (long s) is an "s" to a file system that ignores letter case.
            ("project/AGENT\u{17F}.md", true),
            ("kept/CLAUDE.md", true), ("project/chat.md", true),
            ("project/_CLAUDE.md", false), ("project/CLAUDE-notes.md", false), ("project/SKILL.md", false),
            ("notes/CLAUDE.md/x.md", false),
        ]
        try holdTDLib(asPid: 4242)
        for root in [nil, base.path] {
            let held = try await makeServer(reader: LocalTDLibReader(directory: "/nonexistent"), exportRoot: root)
            for (output, refused) in rows {
                let label = "\(output), root \(root ?? "unset")"
                let args: [String: Value] = ["chat_id": .int(777), "output_path": .string(base.path + "/" + output)]
                let before = try XCTUnwrap(fm.subpaths(atPath: base.path))
                let source = RecordingSource()
                var tdlibError: String?
                do {
                    _ = try await held.dumpInTDLibMode(try parseDumpChatToMarkdownArgs(args), source: source)
                } catch { tdlibError = texts(errorResultFromParse(error)).joined() }
                let fromCache = await held.handleToolCall(name: "dump_chat_to_markdown", arguments: args)

                guard refused else {
                    XCTAssertNil(tdlibError, label)
                    XCTAssertTrue(fm.fileExists(atPath: base.path + "/" + output), label)
                    XCTAssertTrue(texts(fromCache).joined().contains("local_reader_unavailable"), "\(label): reaches the cache")
                    continue
                }
                XCTAssertEqual(fromCache.isError, true, label)
                for shown in [tdlibError ?? "no error", texts(fromCache).joined()] {
                    for words in ["Output path", "CLAUDE.md, CLAUDE.local.md, AGENTS.md or GEMINI.md", "instructions",
                                  "nothing was written"] {
                        XCTAssertTrue(shown.contains(words), "\(label), \(words): \(shown)")
                    }
                }
                XCTAssertEqual(source.calls, 0, "refused before Telegram is asked: \(label)")
                XCTAssertEqual(try XCTUnwrap(fm.subpaths(atPath: base.path)), before, label)
            }
        }
        XCTAssertEqual(try String(contentsOf: base.appendingPathComponent("kept/CLAUDE.md"), encoding: .utf8), "mine")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: base.path + "/project/chat.md"),
                       base.appendingPathComponent("kept/CLAUDE.md").path)
    }

    /// Source pin: the TDLib branch of `dump_chat_to_markdown` needs a live
    /// TDLibClient, so no test reaches it; it must go through
    /// `dumpInTDLibMode`, the only place Server.swift builds a
    /// `MarkdownExporter`, and that one passes the root.
    func testTDLibModeDumpGoesThroughTheTestedSeam() throws {
        let server = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/CheTelegramAllMCPCore/Server.swift")
        let source = try String(contentsOf: server, encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "MarkdownExporter(").count - 1, 1,
                       "Server.swift builds a MarkdownExporter only in dumpInTDLibMode")
        XCTAssertTrue(source.contains("MarkdownExporter(client: source, exportRoot: exportRoot)"))
        XCTAssertTrue(source.contains("result = try await dumpInTDLibMode(parsed, source: tdlib)"))
    }

    // MARK: - Source note

    private let utcPlus8 = TimeZone(secondsFromGMT: 8 * 3600)!

    /// Example "freshness lines" (the server's time zone is UTC+08:00).
    // spectra-scenario: telegram-local-reader / Source note states how old the cache is / freshness lines
    func testSourceNoteStatesTheHolderSkippedRecordsAndFreshness() {
        let note = localCacheNote(holderPid: 4242, result: reader.result, timeZone: utcPlus8)
        XCTAssertTrue(note.contains("source: local-cache"), note)
        XCTAssertTrue(note.contains("4242"), note)
        XCTAssertTrue(note.contains("undecodable records: 1"), note)
        XCTAssertTrue(note.contains("chat 777: newest cached message 2026-04-30"), note)
        XCTAssertTrue(note.contains("chat 888: no cached messages"), note)
        XCTAssertTrue(note.contains("newer messages can exist on Telegram"), note)
    }

    // spectra-scenario: telegram-local-reader / Source note says that replies are not shown / the line on replies
    func testSourceNoteSaysThatRepliesAreNotShown() {
        let lines = localCacheNote(holderPid: 4242, result: reader.result, timeZone: utcPlus8).components(separatedBy: "\n")
        XCTAssertEqual(lines.last, "It does not say which messages are replies, so a message here can be one.")
    }

    /// The date is the server's local date: Unix 1777480000 is 2026-04-29
    /// 16:26 UTC, already 2026-04-30 in UTC+08:00.
    func testFreshnessDateIsTheServersLocalDate() {
        let result = LocalTDLibReader.Result(json: "[]", undecodableCount: 0,
                                             freshness: [.init(chatId: 999, newest: .date(1_777_480_000))])
        let local = localCacheNote(holderPid: nil, result: result, timeZone: utcPlus8)
        let utc = localCacheNote(holderPid: nil, result: result, timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertTrue(local.contains("chat 999: newest cached message 2026-04-30"), local)
        XCTAssertTrue(utc.contains("chat 999: newest cached message 2026-04-29"), utc)
    }
}
