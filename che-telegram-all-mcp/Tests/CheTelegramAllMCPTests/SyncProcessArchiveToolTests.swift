import CheMCPKit
import Darwin
import XCTest
@testable import TelegramAllLib
@testable import CheTelegramAllMCPCore

/// `archive_chat_to_markdown` and `download_message_media` while the resident sync process holds TDLib
/// (PsychQuant/che-msg#62). The process is played by a held lock and a state file that name PID 4242, and by its
/// end of the socket, a real one in a private directory, with fake messages and media behind it.
final class SyncProcessArchiveToolTests: XCTestCase {
    /// Messages of a chat, as TDLib or its local cache gives them. `text` tells the two apart in the day files.
    private final class Messages: ArchiveHistorySource, ArchiveMediaDownloading, LocalCacheReading, @unchecked Sendable {
        let text: String
        var error: Error?
        init(text: String) { self.text = text }

        private func all(_ chatId: Int64) -> [[String: Any]] {
            [["id": NSNumber(value: 9001), "chat_id": NSNumber(value: chatId), "date": NSNumber(value: 1_791_676_800), "type": "text",
              "text": text, "is_outgoing": false, "sender": ["type": "user", "user_id": NSNumber(value: 1001)] as [String: Any]]]
        }
        func page(chatId: Int64, fromMessageId: Int64, limit: Int) async throws -> [[String: Any]] {
            if let error { throw error }
            return ArchiveCursor.strictlyBelow(all(chatId), cursor: fromMessageId)
        }
        func download(fileId: Int) async throws -> String {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("relay-media-\(UUID().uuidString).jpg")
            try Data("synthetic".utf8).write(to: file)
            return file.path
        }
        func message(chatId: Int64, messageId: Int64) async throws -> [String: Any] {
            ["id": NSNumber(value: messageId), "type": "photo", "file": ["id": NSNumber(value: 3), "size": NSNumber(value: 9)]]
        }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) throws -> LocalTDLibReader.Result {
            let page = ArchiveCursor.strictlyBelow(all(chatId), cursor: fromMessageId)
            return .init(json: String(decoding: try JSONSerialization.data(withJSONObject: page), as: UTF8.self),
                         undecodableCount: 0, freshness: [.init(chatId: chatId, newest: .date(1_791_676_800))])
        }
        func getChats(limit: Int) throws -> LocalTDLibReader.Result { throw LocalReaderError.keyNotFound }
        func searchChats(query: String, limit: Int) throws -> LocalTDLibReader.Result { throw LocalReaderError.keyNotFound }
        func searchMessages(chatId: Int64, query: String, limit: Int) throws -> LocalTDLibReader.Result { throw LocalReaderError.keyNotFound }
        func getChat(chatId: Int64) throws -> LocalTDLibReader.Result { throw LocalReaderError.keyNotFound }
        func senderContext(chatId: Int64, userIds: [Int64], chatIds: [Int64]) throws -> SenderContext { throw LocalReaderError.keyNotFound }
        func dumpChatToMarkdown(chatId: Int64, outputPath: String, maxMessages: Int, sinceDate: Date?, untilDate: Date?,
                                selfLabel: String, exportRoot: String?) async throws -> LocalTDLibReader.Result { throw LocalReaderError.keyNotFound }
    }

    private let telegram = Messages(text: "from telegram")
    private var root: URL!
    private var out: URL { root.appendingPathComponent("out") }
    private var server: CheTelegramAllMCPServer!
    private var archiveArgs: [String: Value] { ["chat_id": .int(777), "output_dir": .string(out.path), "utc_offset": .string("+08:00")] }
    private var mediaArgs: [String: Value] { ["chat_id": .int(777), "message_id": .int(5), "output_dir": .string(out.path)] }

    override func setUp() async throws {
        // A socket path holds 103 bytes, which the usual temporary directory nearly uses up.
        var template = Array("/tmp/relay.XXXXXX".utf8CString)
        root = URL(fileURLWithPath: try XCTUnwrap(mkdtemp(&template).map { String(cString: $0) }))
        addTeardownBlock { [root] in try? FileManager.default.removeItem(at: root!) }
        let fd = open(root.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        addTeardownBlock { close(fd) }
        try "4242\n".write(to: root.appendingPathComponent("che-telegram-all-mcp.tdlib.owner"), atomically: true, encoding: .utf8)
        try writeState()
        server = try await CheTelegramAllMCPServer(lock: TDLibProcessLock(cacheDirectory: root, pid: getpid()), idleTimeout: 600,
                                                   reader: Messages(text: "from the cache"),
                                                   chatCache: ChatCacheStore(root: root.appendingPathComponent(".che-msg")))
    }

    private func writeState(heartbeatAge: Int64 = 3) throws {
        try SyncStateFile(cacheDirectory: root).write(
            SyncProcessState(pid: 4242, status: .syncing, tdlibVersion: "1.8.60", tdlibCommit: "cb863c16", userVersion: 14,
                             authorizationState: "ready", connectionState: "connectionStateReady", unsyncedSeconds: 0,
                             updatingSeconds: 0, heartbeatAt: Int64(Date().timeIntervalSince1970) - heartbeatAge))
    }

    /// The sync process's end of the socket. `isSynced` is what its TDLib says at the end of an archive.
    private func serve(isSynced: Bool = true) throws -> SyncRelay {
        let telegram = telegram
        let relay = SyncRelay { request in
            try await request.result(archiver: ChatArchiver(source: telegram, sourceKind: .tdlib, isSynced: { isSynced }),
                                     downloader: telegram, client: TDLibStandIn())
        }
        try relay.start(at: SyncSocket(cacheDirectory: root))
        addTeardownBlock { relay.stopAccepting() }
        return relay
    }

    /// The next connection, or nil when nobody connects within 5 seconds.
    private static func accepted(from listener: Int32) -> UnixStream? {
        var waiting = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        guard poll(&waiting, 1, 5000) == 1 else { return nil }
        return UnixStream(descriptor: accept(listener, nil, nil))
    }

    private func texts(_ result: CallTool.Result) -> [String] {
        result.content.compactMap { if case .text(let text, _, _) = $0 { return text } else { return nil } }
    }

    private func json(_ result: CallTool.Result) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data((texts(result).first ?? "").utf8)) as? [String: Any])
    }

    /// What the chat's day files hold.
    private func archived() throws -> String {
        let directory = out.appendingPathComponent("777")
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return "" }
        return try names.filter { $0.hasSuffix(".md") }.map { try String(contentsOf: directory.appendingPathComponent($0), encoding: .utf8) }
            .joined()
    }

    // MARK: - Handed over

    // spectra-scenario: telegram-chat-archive / Archive through the sync process / one archive and one download handed over
    func testTheSyncProcessArchivesAndDownloads() async throws {
        let relay = try serve()
        let archive = await server.handleToolCall(name: "archive_chat_to_markdown", arguments: archiveArgs)
        XCTAssertEqual(archive.isError, false, "\(texts(archive))")
        XCTAssertEqual(texts(archive).count, 1, "no note about a cache")
        let manifest = try json(archive)
        XCTAssertEqual(manifest["source"] as? String, "tdlib")
        XCTAssertEqual(manifest["bookmark_safe"] as? Bool, true)
        XCTAssertTrue(try archived().contains("from telegram"))

        let media = await server.handleToolCall(name: "download_message_media", arguments: mediaArgs)
        XCTAssertEqual(media.isError, false, "\(texts(media))")
        let path = try XCTUnwrap(json(media)["path"] as? String)
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "synthetic")

        telegram.error = TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests")
        let failed = await server.handleToolCall(name: "archive_chat_to_markdown", arguments: archiveArgs)
        let usual = tdlibErrorResult(code: 429, message: "Too Many Requests")
        XCTAssertEqual(failed.isError, true)
        XCTAssertEqual(texts(failed), texts(usual))

        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen, "the server opens no TDLib")
        withExtendedLifetime(relay) {}
    }

    /// The last row of the same Example: the request arrived, and the process was gone before its answer.
    func testAnArchiveWithoutAnAnswerIsNotRepeatedFromTheCache() async throws {
        let place = SyncSocket(cacheDirectory: root)
        try FileManager.default.createDirectory(at: place.directory, withIntermediateDirectories: true)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        try place.withAddress { XCTAssertEqual(Darwin.bind(listener, $0, $1), 0) }
        XCTAssertEqual(listen(listener, 1), 0)
        addTeardownBlock { close(listener) }
        for (tool, args) in [("archive_chat_to_markdown", archiveArgs), ("download_message_media", mediaArgs)] {
            let gone = Task.detached { _ = Self.accepted(from: listener)?.readLine(limit: 1 << 20) }
            let result = await server.handleToolCall(name: tool, arguments: args)
            await gone.value
            XCTAssertEqual(result.isError, true)
            let error = try json(result)
            XCTAssertEqual(error["type"] as? String, "sync_process_unavailable")
            let message = try XCTUnwrap(error["message"] as? String)
            XCTAssertTrue(message.contains("4242") && message.contains("can still be running") && message.contains("safe"), message)
        }
        XCTAssertEqual(try archived(), "")
    }

    /// A sync process that is not synced can miss messages: the manifest says so, as that of the server would.
    func testAnArchiveByAnUnsyncedProcessIsNotSafeToContinueFrom() async throws {
        let relay = try serve(isSynced: false)
        let result = await server.handleToolCall(name: "archive_chat_to_markdown", arguments: archiveArgs)
        XCTAssertEqual(try json(result)["bookmark_safe"] as? Bool, false)
        XCTAssertEqual(try json(result)["source"] as? String, "tdlib")
        withExtendedLifetime(relay) {}
    }

    /// The arguments are checked in the server first, with the messages they have always had.
    func testBadArgumentsAreNotHandedOver() async throws {
        for (tool, args) in [("archive_chat_to_markdown", archiveArgs), ("download_message_media", mediaArgs)] {
            let result = await server.handleToolCall(name: tool, arguments: args.merging(["output_dir": .string("out")]) { $1 })
            XCTAssertEqual(texts(result), [#"Error: output_dir must be an absolute path; got "out""#], tool)
        }
    }

    /// The column for the sync process; `ToolRoutingTests` has the one for every other holder.
    // spectra-scenario: telegram-tdlib-lifecycle / Archive tool while TDLib is held elsewhere / routing table
    func testOnlyToolsThatNeedNothingButTDLibAreHandedOver() async throws {
        let relay = try serve()
        var arguments = Dictionary(uniqueKeysWithValues: TelegramCallArgumentsTests.least.map { ($0.tool, $0.args) })
        arguments["archive_chat_to_markdown"] = archiveArgs
        arguments["download_message_media"] = mediaArgs
        var routes: [String: Set<String>] = [:]
        for tool in CheTelegramAllMCPServer.defineTools().map(\.name) where !localReaderTools.contains(tool) || arguments[tool] != nil {
            let result = await server.handleToolCall(name: tool, arguments: arguments[tool] ?? [:])
            let payload = try json(result)
            let isCall = payload["asked"] != nil || payload["summary"] != nil
            routes[isCall ? "call" : payload["type"] as? String ?? payload["source"] as? String ?? "", default: []].insert(tool)
        }
        XCTAssertEqual(routes["tdlib"], ["archive_chat_to_markdown"])
        XCTAssertEqual(routes["photo"], ["download_message_media"], "the result of a download has the type of the media")
        XCTAssertEqual(routes["call"], [
            "send_message", "send_document", "send_photo", "edit_message", "delete_messages", "forward_messages", "pin_message",
            "unpin_message", "set_chat_title", "set_chat_description", "mark_as_read", "create_group", "add_chat_member",
            "get_me", "get_user", "get_contacts", "get_chat", "get_chat_members",
        ])
        XCTAssertEqual(routes[""], ["auth_status"])
        XCTAssertEqual(routes["tdlib_in_use"], [
            "auth_set_parameters", "auth_send_phone", "auth_send_code", "auth_send_password", "auth_run", "logout",
        ])
        XCTAssertNil(routes["local_reader_unsupported"])
        withExtendedLifetime(relay) {}
    }

    // MARK: - Not taken

    // spectra-scenario: telegram-chat-archive / The sync process does not take the request / archive and media without the sync process
    func testWithoutTheSyncProcessTheToolsDoWhatTheyDoForAnyOtherHolder() async throws {
        let place = SyncSocket(cacheDirectory: root)
        try await assertNotTaken("its socket is not there")

        try FileManager.default.createDirectory(at: place.directory, withIntermediateDirectories: true)
        let abandoned = socket(AF_UNIX, SOCK_STREAM, 0)
        try place.withAddress { XCTAssertEqual(Darwin.bind(abandoned, $0, $1), 0) }
        close(abandoned)
        try await assertNotTaken("nothing answers at its socket")

        let relay = try serve()
        try writeState(heartbeatAge: 400)
        try await assertNotTaken("it does not seem to run (last heartbeat 400 s ago)", "last heartbeat 401 s ago")
        relay.stopAccepting()

        // A process that is ending: it still has the connection, and refuses what comes in.
        try writeState()
        let listener = try place.listen()
        addTeardownBlock { close(listener) }
        _ = fcntl(listener, F_SETFL, 0)
        let ending = Task.detached {
            for _ in 0..<2 {
                let client = Self.accepted(from: listener)
                _ = client?.readLine(limit: 1 << 20)
                try client?.write(try SyncAnswer.refused("the sync process is releasing TDLib").line())
            }
        }
        try await assertNotTaken("it refused the request: the sync process is releasing TDLib")
        try await ending.value
    }

    /// Both tools without the sync process. A heartbeat can be a second older by the time it is read.
    private func assertNotTaken(_ reason: String, _ orElse: String? = nil, file: StaticString = #filePath, line: UInt = #line) async throws {
        let archive = await server.handleToolCall(name: "archive_chat_to_markdown", arguments: archiveArgs)
        XCTAssertEqual(archive.isError, false, "\(texts(archive))", file: file, line: line)
        let manifest = try json(archive)
        XCTAssertEqual(manifest["source"] as? String, "local-cache", file: file, line: line)
        XCTAssertEqual(manifest["bookmark_safe"] as? Bool, false, file: file, line: line)
        XCTAssertTrue(try archived().contains("from the cache"), file: file, line: line)

        let media = await server.handleToolCall(name: "download_message_media", arguments: mediaArgs)
        XCTAssertEqual(media.isError, true, file: file, line: line)
        let error = try json(media)
        XCTAssertEqual(error["type"] as? String, "tdlib_in_use", file: file, line: line)

        for text in [texts(archive).last ?? "", error["message"] as? String ?? ""] {
            XCTAssertTrue(text.contains("The sync process did not run this: \(reason).") || orElse.map(text.contains) == true, text,
                          file: file, line: line)
        }
    }

    /// Another holder is not asked, and nothing is said about a sync process.
    func testAnotherHolderIsNotAsked() async throws {
        let relay = try serve()
        try "5151\n".write(to: root.appendingPathComponent("che-telegram-all-mcp.tdlib.owner"), atomically: true, encoding: .utf8)
        let result = await server.handleToolCall(name: "archive_chat_to_markdown", arguments: archiveArgs)
        XCTAssertEqual(try json(result)["source"] as? String, "local-cache")
        XCTAssertFalse(texts(result).joined().contains("sync process"), "\(texts(result))")
        withExtendedLifetime(relay) {}
    }
}
