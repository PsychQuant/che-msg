import Darwin
import os
import XCTest
@testable import TelegramAllLib

/// The socket between the MCP server and the sync process (PsychQuant/che-msg#62): a real one in a private
/// directory, with a fake archive behind it.
final class SyncRelayTests: XCTestCase {
    private var cache: URL!
    private var place: SyncSocket { SyncSocket(cacheDirectory: cache) }
    private var output: URL { cache.appendingPathComponent("out") }

    override func setUpWithError() throws {
        cache = try SyncFixture.shortDirectory(for: self)
    }

    private func archive(_ chatId: Int64 = 777) -> SyncRequest {
        .archive(ChatArchiver.Request(chatId: chatId, outputDir: output, afterMessageId: 9000, utcOffset: "+08:00"))
    }

    private func start(_ backend: FakeBackend, at socket: SyncSocket? = nil, peer: @escaping @Sendable (Int32) -> uid_t? = SyncSocket.peerUserID,
                       owner: uid_t = getuid()) throws -> SyncRelay {
        let relay = SyncRelay(peerUserID: peer, owner: owner) { try await backend.run($0) }
        try relay.start(at: socket ?? place)
        addTeardownBlock { relay.stopAccepting() }
        return relay
    }

    private func permissions(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    /// Sends `text` as it is and returns what comes back until the connection ends.
    private func raw(_ text: String) async throws -> String {
        let stream = try place.connect()
        try stream.write(Data(text.utf8))
        return await Task.detached { String(decoding: stream.readLine(limit: 1 << 20) ?? Data(), as: UTF8.self) }.value
    }

    // MARK: - Requests

    // spectra-scenario: telegram-sync-process / A request of another kind / what the socket accepts
    func testTheSocketTakesTheTwoRequestsAndNothingElse() async throws {
        let backend = FakeBackend()
        let relay = try start(backend)
        let media = SyncRequest.media(chatId: 777, messageId: 5, outputDir: output)

        let first = await SyncRelayClient.ask(archive(), at: place)
        XCTAssertEqual(first, .answered(.result("archive 777")))
        let second = await SyncRelayClient.ask(media, at: place)
        XCTAssertEqual(second, .answered(.result("media 777/5")))
        XCTAssertEqual(backend.finished.count, 2)

        for (line, words) in [(#"{"kind":"send_message","chat_id":777,"text":"x"}"#, "the kind of the request is unknown"),
                              (#"{"kind":"archive","output_dir":"/x","utc_offset":"+08:00"}"#, "the request cannot be read"),
                              ("not JSON", "the request cannot be read")] {
            let answer = try await raw(line + "\n")
            XCTAssertEqual(answer, #"{"refused":{"_0":"\#(words)"}}"# + "\n", line)
        }
        XCTAssertEqual(backend.finished.count, 2, "nothing was run")
        withExtendedLifetime(relay) {}
    }

    /// A rule for the parameters is broken: the tool's own error, and nothing is run.
    func testARequestThatBreaksARuleGetsTheToolsError() async throws {
        let backend = FakeBackend()
        let relay = try start(backend)
        let answer = await SyncRelayClient.ask(.media(chatId: 777, messageId: 0, outputDir: output), at: place)
        XCTAssertEqual(answer, .answered(.failure("message_id must be positive; got 0")))
        XCTAssertEqual(backend.finished, [])
        withExtendedLifetime(relay) {}
    }

    func testAnErrorOfTheToolIsAnswered() async throws {
        let backend = FakeBackend()
        backend.error = TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests: retry after 9")
        let relay = try start(backend)
        let answer = await SyncRelayClient.ask(archive(), at: place)
        XCTAssertEqual(answer, .answered(.tdlibError(code: 429, message: "Too Many Requests: retry after 9", hint: nil)))
        withExtendedLifetime(relay) {}
    }

    // spectra-scenario: telegram-sync-process / A peer with another user ID / only the owner
    func testAProcessOfAnotherUserIsNotHeard() async throws {
        let backend = FakeBackend()
        let relay = try start(backend, peer: { _ in 502 }, owner: 501)
        let stream = try place.connect()
        try? stream.write(try archive().line())
        XCTAssertNil(stream.readLine(limit: 1 << 20), "the connection ends without an answer")
        XCTAssertEqual(backend.started, [])
        withExtendedLifetime(relay) {}
    }

    /// The client looks too: it does not hand a request to a process of somebody else.
    func testTheClientAsksOnlyAProcessOfTheSameUser() async throws {
        let backend = FakeBackend()
        let relay = try start(backend)
        let outcome = await SyncRelayClient.ask(archive(), at: place, peerUserID: { _ in 502 }, owner: 501)
        XCTAssertEqual(outcome, .notTaken("its socket belongs to a process of another user"))
        XCTAssertEqual(backend.started, [])
        withExtendedLifetime(relay) {}
    }

    // MARK: - The place

    // spectra-scenario: telegram-sync-process / The place of the socket / permissions, links and long paths
    func testOnlyTheUserCanReachTheSocket() async throws {
        let backend = FakeBackend()
        let first = try start(backend)
        XCTAssertEqual(try permissions(place.directory), 0o700)
        XCTAssertEqual(try permissions(place.url), 0o600)
        first.stopAccepting()
        XCTAssertFalse(FileManager.default.fileExists(atPath: place.url.path), "a process that ends takes its socket away")

        // A directory open to others and the socket of a process that crashed.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: place.directory.path)
        let abandoned = socket(AF_UNIX, SOCK_STREAM, 0)
        try place.withAddress { XCTAssertEqual(Darwin.bind(abandoned, $0, $1), 0) }
        close(abandoned)
        let second = try start(backend)
        XCTAssertEqual(try permissions(place.directory), 0o700)
        XCTAssertEqual(try permissions(place.url), 0o600)
        let answer = await SyncRelayClient.ask(archive(), at: place)
        XCTAssertEqual(answer, .answered(.result("archive 777")))
        second.stopAccepting()

        try FileManager.default.removeItem(at: place.directory)
        let elsewhere = cache.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: place.directory, withDestinationURL: elsewhere)
        XCTAssertThrowsError(try start(backend)) { XCTAssertTrue($0.localizedDescription.contains("symbolic link"), "\($0)") }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path), [])

        let deep = cache.appendingPathComponent(String(repeating: "d", count: 80))
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        XCTAssertThrowsError(try start(backend, at: SyncSocket(cacheDirectory: deep))) {
            XCTAssertTrue($0.localizedDescription.contains("103 bytes"), "\($0)")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: deep.path), [], "looked at before anything is made")
        let outcome = await SyncRelayClient.ask(archive(), at: SyncSocket(cacheDirectory: deep))
        XCTAssertEqual(outcome, .notTaken("the path of its socket is longer than 103 bytes"))
    }

    // spectra-scenario: telegram-sync-process / Something else at the place of the socket / a file named like the socket
    func testAFileAtThePlaceOfTheSocketStaysThere() async throws {
        let backend = FakeBackend()
        try start(backend).stopAccepting()
        let content = Data("somebody's".utf8)
        try content.write(to: place.url)
        XCTAssertThrowsError(try start(backend)) { XCTAssertTrue($0.localizedDescription.contains("is not a socket"), "\($0)") }
        XCTAssertEqual(try Data(contentsOf: place.url), content)

        // One that appears while the socket is served is not removed at the end either.
        try FileManager.default.removeItem(at: place.url)
        let relay = try start(backend)
        try FileManager.default.removeItem(at: place.url)
        try content.write(to: place.url)
        relay.stopAccepting()
        XCTAssertEqual(try Data(contentsOf: place.url), content)
    }

    func testTheClientSaysWhyItsRequestWasNotTaken() async throws {
        let missing = await SyncRelayClient.ask(archive(), at: place)
        XCTAssertEqual(missing, .notTaken("its socket is not there"))

        try FileManager.default.createDirectory(at: place.directory, withIntermediateDirectories: true)
        let abandoned = socket(AF_UNIX, SOCK_STREAM, 0)
        try place.withAddress { XCTAssertEqual(Darwin.bind(abandoned, $0, $1), 0) }
        close(abandoned)
        let unserved = await SyncRelayClient.ask(archive(), at: place)
        XCTAssertEqual(unserved, .notTaken("nothing answers at its socket"))
    }

    // MARK: - Two requests, and the end

    // spectra-scenario: telegram-sync-process / Two requests and a client that goes away / the first client leaves
    func testAClientThatLeavesStopsNothing() async throws {
        let backend = FakeBackend()
        backend.hold(777)
        let relay = try start(backend)
        var leaving: UnixStream? = try place.connect()
        try leaving?.write(try archive(777).line())
        try await eventually { backend.started == [777] }
        let place = self.place, second = archive(888)
        let waiting = Task { await SyncRelayClient.ask(second, at: place) }
        try await eventually { relay.waitingCount == 1 }
        leaving = nil
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(backend.started, [777], "the second waits although the first client has gone")
        backend.release(777)
        let answer = await waiting.value
        XCTAssertEqual(answer, .answered(.result("archive 888")))
        XCTAssertEqual(backend.finished, [777, 888])
        XCTAssertEqual(backend.mostAtOnce, 1)
        XCTAssertNil(leaving)
    }

    // spectra-scenario: telegram-sync-process / Parameters checked when a request starts / a link made while the request waits
    func testTheOutputDirectoryIsCheckedAgainWhenTheRequestStarts() async throws {
        let backend = FakeBackend()
        backend.hold(777)
        let relay = try start(backend)
        let place = self.place, first = archive(777)
        let running = Task { await SyncRelayClient.ask(first, at: place) }
        try await eventually { backend.started == [777] }
        let later = [archive(888), .media(chatId: 888, messageId: 5, outputDir: output)]
        let waiting = later.map { request in Task { await SyncRelayClient.ask(request, at: place) } }
        try await eventually { relay.waitingCount == 2 }

        let rules = cache.appendingPathComponent(".claude/rules")
        try FileManager.default.createDirectory(at: rules, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: output.appendingPathComponent("888"), withDestinationURL: rules)
        backend.release(777)
        for task in waiting {
            guard case .answered(.failure(let message)) = await task.value else { XCTFail("expected the tool's error"); continue }
            XCTAssertTrue(message.contains("leads into a .claude directory"), message)
        }
        _ = await running.value
        XCTAssertEqual(backend.started, [777], "nothing was run")
    }

    func testAfterTheEndWaitingRequestsAreRefusedAndTheRunningOneIsAnswered() async throws {
        let backend = FakeBackend()
        backend.hold(777)
        let relay = try start(backend)
        let place = self.place, first = archive(777), second = archive(888)
        let running = Task { await SyncRelayClient.ask(first, at: place) }
        try await eventually { backend.started == [777] }
        let waiting = Task { await SyncRelayClient.ask(second, at: place) }
        try await eventually { relay.waitingCount == 1 }

        relay.stopAccepting()
        let refused = await waiting.value
        XCTAssertEqual(refused, .notTaken("it refused the request: the sync process is releasing TDLib"))
        XCTAssertTrue(relay.isRunning)
        let late = await SyncRelayClient.ask(second, at: place)
        XCTAssertEqual(late, .notTaken("its socket is not there"))

        backend.release(777)
        let answer = await running.value
        XCTAssertEqual(answer, .answered(.result("archive 777")))
        try await eventually { !relay.isRunning }
        XCTAssertEqual(backend.finished, [777])
    }

    // spectra-scenario: telegram-sync-process / A request that is cancelled gets no answer / an archive that ends with an error as soon as it is cancelled
    func testTheConnectionHasEndedBeforeTheRequestIsCancelled() async throws {
        let isWaiting = OSAllocatedUnfairLock(initialState: false), clientHasHeard = DispatchSemaphore(value: 0)
        let held = Held(), request = archive(), place = self.place
        let relay = SyncRelay { _ in
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { held.continuation = $0; isWaiting.withLock { $0 = true } }
            } onCancel: {
                // Runs inside `cancel()`, so what `abandon` does after that has not been done yet.
                held.connectionHadEnded = clientHasHeard.wait(timeout: .now() + 5) == .success
                held.continuation?.resume(throwing: CancellationError())
            }
        }
        try relay.start(at: place)
        let asked = Task { () -> SyncRelayClient.Outcome in
            defer { clientHasHeard.signal() }
            return await SyncRelayClient.ask(request, at: place)
        }
        try await eventually { isWaiting.withLock { $0 } }
        relay.stopAccepting()
        relay.abandon()
        let outcome = await asked.value
        XCTAssertEqual(outcome, .lost)
        try await eventually { !relay.isRunning }
        XCTAssertTrue(held.connectionHadEnded, "an error it ends with could still be sent")
    }

    private final class Held: @unchecked Sendable {
        var continuation: CheckedContinuation<String, Error>?
        var connectionHadEnded = false
    }

    /// Writing to a client that had gone before its connection was accepted would end the process by SIGPIPE.
    func testClientsThatLeaveBeforeTheyAreHeardDoNoHarm() async throws {
        let backend = FakeBackend()
        let relay = try start(backend)
        for _ in 0..<50 { _ = try place.connect() }
        let answer = await SyncRelayClient.ask(archive(), at: place)
        XCTAssertEqual(answer, .answered(.result("archive 777")))
        withExtendedLifetime(relay) {}
    }

    /// The request was sent, and the other side is gone: nobody knows how far it got.
    func testAConnectionThatEndsWithoutAnAnswerIsLost() async throws {
        try FileManager.default.createDirectory(at: place.directory, withIntermediateDirectories: true)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        try place.withAddress { XCTAssertEqual(Darwin.bind(listener, $0, $1), 0) }
        XCTAssertEqual(listen(listener, 1), 0)
        let place = self.place, request = archive()
        let asked = Task { await SyncRelayClient.ask(request, at: place) }
        let got = await Task.detached { () -> Data? in
            let connection = UnixStream(descriptor: accept(listener, nil, nil))
            return connection.readLine(limit: 1 << 20)
        }.value
        // Not the bytes: the order of the keys differs from one encoding to the next.
        let line = try XCTUnwrap(got)
        XCTAssertEqual(line.last, UInt8(ascii: "\n"))
        XCTAssertEqual(try SyncRequest(line: line), request)
        let outcome = await asked.value
        XCTAssertEqual(outcome, .lost)
        close(listener)
    }
}

/// The archive behind the relay: a request of a chat that is held runs until it is released.
final class FakeBackend: @unchecked Sendable {
    private let lock = NSLock()
    private var held: Set<Int64> = []
    private var running = 0
    private var _started: [Int64] = [], _finished: [Int64] = [], _ended: [Int64] = [], _mostAtOnce = 0
    var error: Error?
    /// A held request goes on although it was cancelled.
    var ignoresCancellation = false

    var started: [Int64] { lock.withLock { _started } }
    var finished: [Int64] { lock.withLock { _finished } }
    /// Those that are over, also by an error.
    var ended: [Int64] { lock.withLock { _ended } }
    var mostAtOnce: Int { lock.withLock { _mostAtOnce } }
    func hold(_ chatId: Int64) { _ = lock.withLock { held.insert(chatId) } }
    func release(_ chatId: Int64) { _ = lock.withLock { held.remove(chatId) } }

    func run(_ request: SyncRequest) async throws -> String {
        let (chatId, result): (Int64, String) = switch request {
        case .archive(let archive): (archive.chatId, "archive \(archive.chatId)")
        case .media(let chatId, let messageId, _): (chatId, "media \(chatId)/\(messageId)")
        case .call(.sendMessage(let chatId, let text, _, _)): (chatId, "sent \(text)")
        case .call(let call): (0, "\(call)")
        }
        lock.withLock { _started.append(chatId); running += 1; _mostAtOnce = max(_mostAtOnce, running) }
        defer { lock.withLock { _ended.append(chatId) } }
        while lock.withLock({ held.contains(chatId) }) {
            do { try await Task.sleep(nanoseconds: 1_000_000) } catch { if !ignoresCancellation { throw error } }
        }
        lock.withLock { _finished.append(chatId); running -= 1 }
        if let error { throw error }
        return result
    }
}

/// Waits for something that happens on another thread, at most 10 seconds.
func eventually(file: StaticString = #filePath, line: UInt = #line, _ condition: () async -> Bool) async throws {
    for _ in 0..<5000 {
        if await condition() { return }
        try await Task.sleep(nanoseconds: 2_000_000)
    }
    XCTFail("did not happen", file: file, line: line)
}
