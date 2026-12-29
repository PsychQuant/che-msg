import CheMCPKit
import Darwin
import TelegramAllLib
import XCTest
@testable import CheTelegramAllMCPCore

/// What the server answers while the resident sync process holds TDLib (PsychQuant/che-msg#62). The process is
/// played by a second open file description that holds the lock, with PID 4242 as its owner, and a state file
/// that names it; everything lives in a private cache directory.
final class SyncProcessRoutingTests: XCTestCase {
    private struct EmptyReader: LocalCacheReading {
        private var result: LocalTDLibReader.Result { .init(json: "[]", undecodableCount: 0, freshness: []) }
        func getChats(limit: Int) throws -> LocalTDLibReader.Result { result }
        func searchChats(query: String, limit: Int) throws -> LocalTDLibReader.Result { result }
        func getChat(chatId: Int64) throws -> LocalTDLibReader.Result { result }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) throws -> LocalTDLibReader.Result { result }
        func searchMessages(chatId: Int64, query: String, limit: Int) throws -> LocalTDLibReader.Result { result }
        func senderContext(chatId: Int64, userIds: [Int64], chatIds: [Int64]) throws -> SenderContext {
            SenderContext(chatType: nil, userNames: [:], chatTitles: [:])
        }
        func dumpChatToMarkdown(chatId: Int64, outputPath: String, maxMessages: Int, sinceDate: Date?, untilDate: Date?,
                                selfLabel: String, exportRoot: String?) async throws -> LocalTDLibReader.Result { result }
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var cache: URL!

    override func setUpWithError() throws {
        cache = FileManager.default.temporaryDirectory.appendingPathComponent("sync-routing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        addTeardownBlock { [cache] in try? FileManager.default.removeItem(at: cache!) }
    }

    private func state(pid: Int32 = 4242, status: SyncProcessState.Status = .syncing, authorization: String? = "ready",
                       connection: String? = "connectionStateReady", unsynced: Int = 0, updating: Int = 0,
                       age: Int64 = 3, now: Date = SyncProcessRoutingTests.now) -> SyncProcessState {
        SyncProcessState(pid: pid, status: status, tdlibVersion: "1.8.60", tdlibCommit: "cb863c16", userVersion: 14,
                         authorizationState: authorization, connectionState: connection, unsyncedSeconds: unsynced,
                         updatingSeconds: updating, heartbeatAt: Int64(now.timeIntervalSince1970) - age)
    }

    private func holdTDLib(asPid pid: Int32) throws {
        let fd = open(cache.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        addTeardownBlock { close(fd) }
        try "\(pid)\n".write(to: cache.appendingPathComponent("che-telegram-all-mcp.tdlib.owner"), atomically: true, encoding: .utf8)
    }

    private func makeServer() async throws -> CheTelegramAllMCPServer {
        try await CheTelegramAllMCPServer(lock: TDLibProcessLock(cacheDirectory: cache, pid: getpid()), idleTimeout: 600,
                                          reader: EmptyReader(), chatCache: ChatCacheStore(root: cache.appendingPathComponent(".che-msg")))
    }

    private func texts(_ result: CallTool.Result) -> [String] {
        result.content.compactMap { if case .text(let text, _, _) = $0 { return text } else { return nil } }
    }

    private func json(_ result: CallTool.Result) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data((texts(result).first ?? "").utf8)) as? [String: Any])
    }

    // MARK: - Source note

    // spectra-scenario: telegram-local-reader / Source note while the sync process holds TDLib / the line for each state
    func testTheSourceNoteSaysHowCurrentTheSyncProcessIs() throws {
        let rows: [(SyncProcessState, String)] = [
            (state(), "sync process: heartbeat 3 s ago, connectionStateReady"),
            (state(connection: "connectionStateUpdating", unsynced: 45),
             "sync process: heartbeat 3 s ago, connectionStateUpdating, not synced for 45 s"),
            (state(connection: nil, unsynced: 1),
             "sync process: heartbeat 3 s ago, no connection state reported yet, not synced for 1 s"),
            (state(age: 400), "sync process: it does not seem to run (last heartbeat 400 s ago), so messages sent since then can be missing"),
        ]
        let result = LocalTDLibReader.Result(json: "[]", undecodableCount: 0, freshness: [.init(chatId: 888, newest: .noMessages)])
        for (state, line) in rows {
            let note = localCacheNote(holderPid: 4242, syncProcess: state, result: result, now: Self.now).components(separatedBy: "\n")
            XCTAssertEqual(note.filter { $0.hasPrefix("sync process:") }, [line])
            XCTAssertTrue(note[1].contains("the sync process (PID 4242)"), note[1])
            // The lines of every other holder are still there.
            let usual = localCacheNote(holderPid: 4242, result: result).components(separatedBy: "\n")
            XCTAssertEqual(note.filter { !$0.hasPrefix("sync process:") }.enumerated().filter { $0.offset != 1 }.map(\.element),
                           usual.enumerated().filter { $0.offset != 1 }.map(\.element))
        }
    }

    func testAnAnswerFromTheCacheCarriesTheLineOnlyForTheSyncProcess() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let file = SyncStateFile(cacheDirectory: cache)

        try file.write(state(now: Date()))
        let answer = await server.handleToolCall(name: "get_chats", arguments: [:])
        XCTAssertTrue(texts(answer)[1].contains("\nsync process: heartbeat "), texts(answer)[1])

        try file.write(state(pid: 5151, now: Date()))
        let other = await server.handleToolCall(name: "get_chats", arguments: [:])
        XCTAssertFalse(texts(other)[1].contains("sync process"), texts(other)[1])
        XCTAssertTrue(texts(other)[1].contains("another process (PID 4242)"), texts(other)[1])
    }

    // MARK: - auth_status

    // spectra-scenario: telegram-auth-coordination / auth_status while the sync process holds TDLib / answers by state
    func testAuthStatusByState() throws {
        struct Row { let state: SyncProcessState, reported: String, stalled: Bool, running: Bool, tool: String? }
        let rows = [
            Row(state: state(), reported: "ready", stalled: false, running: true, tool: nil),
            Row(state: state(connection: "connectionStateUpdating", unsynced: 60, updating: 60),
                reported: "ready", stalled: false, running: true, tool: nil),
            Row(state: state(connection: "connectionStateUpdating", unsynced: 130, updating: 130),
                reported: "ready", stalled: true, running: true, tool: "logout"),
            Row(state: state(status: .needsLogin, authorization: "waitingForPhoneNumber", connection: nil),
                reported: "waitingForPhoneNumber", stalled: false, running: true, tool: "auth_run"),
            Row(state: state(status: .stopped, authorization: nil, connection: nil),
                reported: "waitingForParameters", stalled: false, running: true, tool: "auth_status"),
            Row(state: state(age: 400), reported: "ready", stalled: false, running: false, tool: "auth_status"),
        ]
        for (index, row) in rows.enumerated() {
            let result = authStatusResult(syncProcess: row.state, now: Self.now)
            XCTAssertEqual(result.isError, false, "row \(index)")
            let payload = try json(result)
            XCTAssertEqual(Set(payload.keys), ["state", "next_step", "last_error", "keychain_lookup", "connection_state",
                                               "unsynced_seconds", "sync_stalled", "sync_process"])
            XCTAssertEqual(payload["state"] as? String, row.reported, "row \(index)")
            XCTAssertEqual(payload["connection_state"] as? String, row.state.connectionState, "row \(index)")
            XCTAssertEqual(payload["unsynced_seconds"] as? Int, row.state.unsyncedSeconds, "row \(index)")
            XCTAssertEqual(payload["sync_stalled"] as? Bool, row.stalled, "row \(index)")
            XCTAssertTrue(payload["last_error"] is NSNull && payload["keychain_lookup"] is NSNull, "row \(index)")
            XCTAssertEqual((payload["next_step"] as? [String: Any])?["tool"] as? String, row.tool, "row \(index)")
            let process = try XCTUnwrap(payload["sync_process"] as? [String: Any])
            XCTAssertEqual(process["pid"] as? Int, 4242)
            XCTAssertEqual(process["status"] as? String, row.state.status.rawValue)
            XCTAssertEqual(process["heartbeat_age_seconds"] as? Int, row.running ? 3 : 400)
            XCTAssertEqual(process["running"] as? Bool, row.running, "row \(index)")
        }
    }

    /// The tools `next_step` names need TDLib, which the sync process holds: each hint says what comes first.
    func testTheHintsSayWhatHasToHappenToTheSyncProcess() throws {
        func hint(_ state: SyncProcessState) throws -> String {
            try XCTUnwrap((json(authStatusResult(syncProcess: state, now: Self.now))["next_step"] as? [String: Any])?["hint"] as? String)
        }
        let stalled = try hint(state(connection: "connectionStateUpdating", updating: 130))
        XCTAssertTrue(stalled.hasPrefix("The sync process (PID 4242) has to be ended first"), stalled)
        XCTAssertTrue(stalled.contains("First ask the user"), stalled)
        let login = try hint(state(status: .needsLogin, authorization: "waitingForPhoneNumber", connection: nil))
        XCTAssertTrue(login.hasPrefix("The sync process is about to release TDLib"), login)
        XCTAssertTrue(login.contains("phone number"), login)
        let opening = try hint(state(authorization: "waitingForParameters", connection: nil))
        XCTAssertTrue(opening.contains("opening or closing TDLib") && opening.contains("again in a few seconds"), opening)
        let gone = try hint(state(age: 400))
        XCTAssertTrue(gone.contains("4242") && gone.contains("400 s") && gone.contains("ask the user"), gone)
    }

    func testAuthStatusIsAnsweredFromTheStateFileOnlyForTheSyncProcess() async throws {
        try holdTDLib(asPid: 4242)
        let server = try await makeServer()
        let file = SyncStateFile(cacheDirectory: cache)

        try file.write(state(now: Date()))
        let answer = await server.handleToolCall(name: "auth_status", arguments: [:])
        XCTAssertEqual(answer.isError, false)
        XCTAssertEqual(try json(answer)["state"] as? String, "ready")

        try file.write(state(pid: 5151, now: Date()))
        let other = await server.handleToolCall(name: "auth_status", arguments: [:])
        XCTAssertEqual(other.isError, true)
        XCTAssertEqual(try json(other)["type"] as? String, "tdlib_in_use")

        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen, "no TDLib client may be created while the sync process holds TDLib")
    }

    // MARK: - Messages

    // spectra-scenario: telegram-sync-process / A command while the sync process holds TDLib / the two messages
    func testMessagesNameTheSyncProcess() async throws {
        try holdTDLib(asPid: 4242)
        try SyncStateFile(cacheDirectory: cache).write(state(now: Date()))
        let server = try await makeServer()

        let sent = try json(await server.handleToolCall(name: "send_message", arguments: ["chat_id": .int(1), "text": "x"]))
        XCTAssertEqual(sent["type"] as? String, "tdlib_in_use")
        XCTAssertEqual(sent["lock_holder_pid"] as? Int, 4242)
        let command = try XCTUnwrap(TDLibCommandSession.acquire(TDLibProcessLock(cacheDirectory: cache, pid: getpid())))
        for message in [try XCTUnwrap(sent["message"] as? String), command] {
            XCTAssertTrue(message.contains("the sync process (PID 4242)"), message)
            XCTAssertTrue(message.contains("telegram-all sync run"), message)
            // launchd starts an installed one again after a signal.
            XCTAssertTrue(message.contains("telegram-all sync uninstall"), message)
            XCTAssertFalse(message.contains("idle timeout"), message)
        }

        let unsupported = try json(await server.handleToolCall(name: "get_me", arguments: [:]))
        XCTAssertEqual(unsupported["type"] as? String, "local_reader_unsupported")
        XCTAssertTrue((unsupported["message"] as? String)?.contains("the sync process (PID 4242)") == true)
    }

    // MARK: - The server's own reader

    /// The reader the server uses for the real database directory, here for an empty one.
    func testTheServersReaderChecksTheVersionOfTheSyncProcess() throws {
        try holdTDLib(asPid: 4242)
        try SyncStateFile(cacheDirectory: cache).write(
            SyncProcessState(pid: 4242, status: .syncing, tdlibVersion: "1.8.61", tdlibCommit: "0123abcd", userVersion: 14,
                             authorizationState: "ready", connectionState: "connectionStateReady", unsyncedSeconds: 0,
                             updatingSeconds: 0, heartbeatAt: 1_800_000_000))
        let empty = cache.appendingPathComponent("tdlib")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let reader = CheTelegramAllMCPServer.localReader(directory: empty.path, syncHolder: SyncHolder(cacheDirectory: cache))
        XCTAssertThrowsError(try reader.getChats(limit: 1)) {
            XCTAssertEqual(($0 as? LocalReaderError)?.reason, "unsupported_tdlib_version", "\($0)")
        }
    }
}
