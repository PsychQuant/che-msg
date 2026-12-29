import CheMCPKit
import Darwin
import XCTest
@testable import TelegramAllLib
@testable import CheTelegramAllMCPCore

/// The tools that only ask TDLib for something, while the resident sync process holds TDLib (PsychQuant/che-msg#216).
/// The process is played by a held lock and a state file that name PID 4242, and by its end of the socket, a real one
/// in a private directory, with a stand-in for TDLib behind it.
final class SyncProcessCallToolTests: XCTestCase {
    private struct Gone: LocalizedError { let errorDescription: String? = "the chat is of another type" }

    private let telegram = TDLibStandIn()
    private var root: URL!
    private var server: CheTelegramAllMCPServer!
    private let message: [String: Value] = ["chat_id": .int(777), "text": "hello"]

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
                                                   chatCache: ChatCacheStore(root: root.appendingPathComponent(".che-msg")))
    }

    override func tearDown() async throws {
        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen, "the server opens no TDLib of its own")
    }

    private func writeState(connection: String = "connectionStateReady", unsynced: Int = 0) throws {
        try SyncStateFile(cacheDirectory: root).write(Self.state(connection: connection, unsynced: unsynced))
    }

    private static func state(connection: String, unsynced: Int) -> SyncProcessState {
        SyncProcessState(pid: 4242, status: .syncing, tdlibVersion: "1.8.60", tdlibCommit: "cb863c16", userVersion: 14,
                         authorizationState: "ready", connectionState: connection, unsyncedSeconds: unsynced,
                         updatingSeconds: unsynced, heartbeatAt: Int64(Date().timeIntervalSince1970) - 3)
    }

    /// The sync process's end of the socket; `before` runs when a request has arrived.
    private func serve(before: @escaping @Sendable () throws -> Void = {}) throws {
        let relay = SyncRelay { [telegram] request in
            guard case .call(let call) = request else { throw Gone() }
            try before()
            return try await call.run(on: telegram)
        }
        try relay.start(at: SyncSocket(cacheDirectory: root))
        addTeardownBlock { relay.stopAccepting() }
    }

    /// A process that reads one request and then answers `line`, or ends the connection without an answer.
    private func serveOnce(_ line: Data?) throws -> Task<Void, Never> {
        let listener = try SyncSocket(cacheDirectory: root).listen()
        return Task.detached {
            defer { close(listener) }
            var waiting = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 5000) == 1 else { return }
            let client = UnixStream(descriptor: accept(listener, nil, nil))
            _ = client.readLine(limit: 1 << 20)
            if let line { try? client.write(line) }
        }
    }

    private func texts(_ result: CallTool.Result) -> [String] {
        result.content.compactMap { if case .text(let text, _, _) = $0 { return text } else { return nil } }
    }

    private func json(_ result: CallTool.Result) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data((texts(result).first ?? "").utf8)) as? [String: Any])
    }

    // MARK: - Handed over

    // spectra-scenario: telegram-tdlib-lifecycle / A tool handed to the sync process / each tool with its answers and errors
    func testEachToolAnswersAsItDoesWithTheServersOwnTDLib() async throws {
        try serve()
        let errors: [Error?] = [nil, TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests: retry after 9"), Gone()]
        for (tool, args, call) in TelegramCallArgumentsTests.least {
            for error in errors {
                let own = TDLibStandIn()
                own.error = error
                telegram.error = error
                telegram.forget()
                let expected: CallTool.Result
                do {
                    expected = CallTool.Result(content: [.text(try await call.run(on: own))], isError: false)
                } catch { expected = toolErrorResult(error) }
                let result = await server.handleToolCall(name: tool, arguments: args)
                XCTAssertEqual(texts(result), texts(withMessageNotice(expected, tool: tool)), tool)
                XCTAssertEqual(result.isError, expected.isError, tool)
                XCTAssertEqual(telegram.asked, own.asked, "\(tool): asked once, for the same")
            }
        }
    }

    // spectra-scenario: telegram-tdlib-lifecycle / A read handed to an unsynced sync process / which tools carry the note
    func testOnlyReadsSayThatTheSyncProcessIsNotSynced() async throws {
        try serve()
        try writeState(connection: "connectionStateUpdating", unsynced: 40)
        for (tool, args, call) in TelegramCallArgumentsTests.least {
            let notes = texts(await server.handleToolCall(name: tool, arguments: args)).filter { $0.hasPrefix("sync: not-synced\n") }
            XCTAssertEqual(notes.count, call.changesTelegram ? 0 : 1, tool)
            XCTAssertFalse(notes.joined().contains("logout"), tool)
        }
        try writeState(connection: "connectionStateUpdating", unsynced: 400)
        let stalled = texts(await server.handleToolCall(name: "get_me", arguments: [:])).last ?? ""
        XCTAssertTrue(stalled.contains("logout") && stalled.contains("The sync process (PID 4242) has to be ended first"), stalled)
    }

    // spectra-scenario: telegram-tdlib-lifecycle / A read during which the sync process loses its connection / the state after the answer
    func testTheNoteTellsTheStateAfterTheAnswer() async throws {
        let states = SyncStateFile(cacheDirectory: root)
        let later = Self.state(connection: "connectionStateUpdating", unsynced: 40)
        try serve { try states.write(later) }
        let notes = texts(await server.handleToolCall(name: "get_me", arguments: [:])).dropFirst()
        XCTAssertTrue(notes.contains { $0.hasPrefix("sync: not-synced\n") }, "\(notes)")
    }

    // MARK: - Checked before and after

    // spectra-scenario: telegram-file-sending / Files of a call that is handed over / refused by the server and by the sync process
    func testFilesAreCheckedByBothSides() async throws {
        let link = root.appendingPathComponent("report.txt"), secrets = root.appendingPathComponent("gh")
        try FileManager.default.createDirectory(at: secrets, withIntermediateDirectories: true)
        try Data("token".utf8).write(to: secrets.appendingPathComponent("hosts.yml"))
        let before = ProcessInfo.processInfo.environment["GH_CONFIG_DIR"]
        setenv("GH_CONFIG_DIR", secrets.path, 1)
        addTeardownBlock { if let before { setenv("GH_CONFIG_DIR", before, 1) } else { unsetenv("GH_CONFIG_DIR") } }

        let args: [String: Value] = ["chat_id": .int(777), "paths": .array([.string(link.path)])]
        let missing = await server.handleToolCall(name: "send_document", arguments: args)
        XCTAssertEqual(texts(missing), ["Error: not found: \(link.path)"], "the server itself; nobody listens on the socket")

        // The link names another file by the time the sync process looks at it, and that process does not have the
        // session's environment: launchd starts it.
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/etc/hosts")
        try serve {
            unsetenv("GH_CONFIG_DIR")
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secrets.appendingPathComponent("hosts.yml"))
        }
        let swapped = await server.handleToolCall(name: "send_document", arguments: args)
        XCTAssertEqual(texts(swapped), ["Error: in a protected directory: \(link.path)"], "the path as it was given")
        XCTAssertEqual(telegram.asked, [])
    }

    func testAWrongArgumentIsTheToolsOwnErrorAndIsNotHandedOver() async throws {
        let result = await server.handleToolCall(name: "send_message", arguments: ["chat_id": .int(777)])
        XCTAssertEqual(texts(result), ["Error: text is required"])
    }

    // MARK: - Not done, or not known

    // spectra-scenario: telegram-tdlib-lifecycle / The sync process does not take a call / where it can break
    func testACallThatIsNotTakenSaysThatNothingWasDone() async throws {
        let socket = "The sync process did not run this: its socket is not there."
        let sent = try json(await server.handleToolCall(name: "send_message", arguments: message))
        XCTAssertEqual(sent["type"] as? String, "tdlib_in_use")
        XCTAssertTrue((sent["message"] as? String)?.contains(socket) == true, "\(sent)")
        let read = try json(await server.handleToolCall(name: "get_me", arguments: [:]))
        XCTAssertEqual(read["type"] as? String, "local_reader_unsupported")
        XCTAssertTrue((read["message"] as? String)?.contains(socket) == true, "\(read)")

        let old = try serveOnce(SyncAnswer.refused("the kind of the request is unknown").line())
        let refused = try json(await server.handleToolCall(name: "send_message", arguments: message))
        await old.value
        XCTAssertEqual(refused["type"] as? String, "tdlib_in_use")
        XCTAssertTrue((refused["message"] as? String)?.contains("update telegram-all and run telegram-all sync install again") == true, "\(refused)")
        XCTAssertFalse((sent["message"] as? String)?.contains("sync install again") == true, "only for an older process")
    }

    // spectra-scenario: telegram-tdlib-lifecycle / A call the sync process does not know / a name of a later version
    func testAnUnknownCallAdvisesAnUpdate() async throws {
        let place = SyncSocket(cacheDirectory: root)
        try serve()
        let stream = try place.connect()
        stream.setTimeout(seconds: 20)
        try stream.write(Data((#"{"kind":"call","call":{"future_call":{}}}"# + "\n").utf8))
        let line = await Task.detached { stream.readLine(limit: 1 << 20) }.value
        guard case .refused(let reason) = try SyncAnswer(line: try XCTUnwrap(line)) else { return XCTFail("taken") }
        XCTAssertTrue(reason.contains(SyncRequest.unknownKind), "the text for which the server gives the advice: \(reason)")
    }

    func testEachToolThatWritesSaysWhatALostAnswerMeans() throws {
        let tools = Dictionary(uniqueKeysWithValues: CheTelegramAllMCPServer.defineTools().map { ($0.name, $0.description ?? "") })
        for (tool, _, call) in TelegramCallArgumentsTests.least {
            let text = try XCTUnwrap(tools[tool])
            XCTAssertEqual(text.components(separatedBy: "sync_process_unavailable").count, call.changesTelegram ? 2 : 1, tool)
            XCTAssertEqual(text.contains("look at the chat before repeating"), call.changesTelegram, tool)
        }
    }

    // spectra-scenario: telegram-tdlib-lifecycle / A call without an answer / a write and a read
    func testAWriteWithoutAnAnswerIsNotSaidToBeSafeToRepeat() async throws {
        for (tool, args, call) in TelegramCallArgumentsTests.least {
            let gone = try serveOnce(nil)
            let result = await server.handleToolCall(name: tool, arguments: args)
            await gone.value
            XCTAssertEqual(result.isError, true, tool)
            let error = try json(result)
            XCTAssertEqual(error["type"] as? String, "sync_process_unavailable", tool)
            XCTAssertEqual(error["lock_holder_pid"] as? Int, 4242, tool)
            let text = try XCTUnwrap(error["message"] as? String)
            XCTAssertEqual(text.contains("may have been done"), call.changesTelegram, text)
            XCTAssertEqual(text.contains("before repeating"), call.changesTelegram, text)
            XCTAssertEqual(text.contains("changes nothing"), !call.changesTelegram, text)
            XCTAssertFalse(text.contains("safe") || text.contains("files"), text)
        }
    }

    // MARK: - Texts that name what the server would do with its own TDLib

    // spectra-scenario: telegram-tdlib-lifecycle / A next step that fits the sync process / an unknown chat and a closed TDLib
    func testTheNextStepFitsTheSyncProcess() async throws {
        try serve()
        telegram.error = TDLibClient.TDError.unknownChat(chatId: 777, code: 400, message: "Chat not found")
        let unknown = try json(await server.handleToolCall(name: "send_message", arguments: message))
        XCTAssertEqual(unknown["code"] as? Int, 400)
        XCTAssertEqual(unknown["message"] as? String, "Chat not found")
        let hint = try XCTUnwrap(unknown["hint"] as? String)
        XCTAssertTrue(hint.contains("does not load the chat") && hint.contains(SyncHolder.releaseHint), hint)

        for error in [TDLibClient.TDError.sessionClosed, .notAuthenticated] {
            telegram.error = error
            let text = texts(await server.handleToolCall(name: "send_message", arguments: message)).joined()
            XCTAssertTrue(text.contains("auth_status") && text.hasSuffix("."), text)
            XCTAssertFalse(text.contains("/mcp") || text.contains("auth_send_phone"), text)
        }
    }
}
