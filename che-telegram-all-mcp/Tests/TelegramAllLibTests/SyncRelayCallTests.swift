import XCTest
@testable import TelegramAllLib

/// Calls of the tools that only ask TDLib for something, on the socket of the sync process (PsychQuant/che-msg#216):
/// a real socket in a private directory, with a fake TDLib behind it.
final class SyncRelayCallTests: XCTestCase {
    private let backend = FakeBackend()
    private var cache: URL!
    private var relay: SyncRelay!
    private var place: SyncSocket { SyncSocket(cacheDirectory: cache) }

    override func setUpWithError() throws {
        cache = try SyncFixture.shortDirectory(for: self)
        relay = SyncRelay { [backend] in try await backend.run($0) }
        try relay.start(at: place)
        addTeardownBlock { [relay] in relay?.stopAccepting() }
    }

    private func archive(_ chatId: Int64) -> SyncRequest {
        .archive(ChatArchiver.Request(chatId: chatId, outputDir: cache.appendingPathComponent("out"), utcOffset: "+08:00"))
    }

    private func message(_ chatId: Int64) -> SyncRequest {
        .call(.sendMessage(chatId: chatId, text: "to \(chatId)", replyToMessageId: nil, timeoutSeconds: 60))
    }

    private func ask(_ request: SyncRequest) -> Task<SyncRelayClient.Outcome, Never> {
        Task { [place] in await SyncRelayClient.ask(request, at: place) }
    }

    /// What `asked` ended with, nil after 20 seconds: a request that is never answered fails its test and does not
    /// hang the suite.
    private func outcome(_ asked: Task<SyncRelayClient.Outcome, Never>) async -> SyncRelayClient.Outcome? {
        await finished(within: 20) { await asked.value }
    }

    /// The answer on a connection of the test's own, nil when it ends or after 20 seconds.
    private func answer(on stream: UnixStream) async throws -> SyncAnswer? {
        stream.setTimeout(seconds: 20)
        return try await Task.detached { stream.readLine(limit: 1 << 20) }.value.map { try SyncAnswer(line: $0) }
    }

    // spectra-scenario: telegram-sync-process / A call while an archive runs / two sends beside an archive
    func testCallsRunBesideAnArchiveAndEachOther() async throws {
        for chat: Int64 in [777, 1, 2] { backend.hold(chat) }
        let first = ask(archive(777))
        try await eventually { self.backend.started == [777] }
        let second = ask(archive(888))
        try await eventually { self.relay.waitingCount == 1 }

        let sends = [ask(message(1)), ask(message(2))]
        try await eventually { Set(self.backend.started) == [777, 1, 2] }
        backend.release(2)
        let later = await outcome(sends[1])
        XCTAssertEqual(later, .answered(.result("sent to 2")), "it waits for neither the archive nor the other send")
        backend.release(1)
        let earlier = await outcome(sends[0])
        XCTAssertEqual(earlier, .answered(.result("sent to 1")))
        XCTAssertFalse(backend.started.contains(888), "archives still wait for each other")

        backend.release(777)
        let archives = [await outcome(first), await outcome(second)]
        XCTAssertEqual(archives, [.answered(.result("archive 777")), .answered(.result("archive 888"))])
    }

    // spectra-scenario: telegram-sync-process / The client of a call goes away / a call and an archive whose clients are cancelled
    func testACancelledClientCancelsItsCallButNotItsArchive() async throws {
        backend.hold(1)
        backend.hold(777)
        let send = ask(message(1)), running = ask(archive(777))
        try await eventually { Set(self.backend.started) == [777, 1] }
        send.cancel()
        running.cancel()
        let outcomes = [await outcome(send), await outcome(running)]
        XCTAssertEqual(outcomes, [.lost, .lost], "the client waits no longer")
        try await eventually { self.backend.ended == [1] }
        XCTAssertEqual(backend.finished, [], "the call was cancelled")
        backend.release(777)
        try await eventually { self.backend.finished == [777] }
    }

    func testAClientCancelledBeforeItAsksHandsNothingOver() async throws {
        let gate = AsyncStream<Void>.makeStream()
        let request = message(1), place = self.place
        let asked = Task { () -> SyncRelayClient.Outcome in
            for await _ in gate.stream {}
            return await SyncRelayClient.ask(request, at: place)
        }
        asked.cancel()
        gate.continuation.finish()
        let result = await outcome(asked)
        XCTAssertEqual(result, .notTaken("the call was cancelled"))
        XCTAssertEqual(backend.started, [])
    }

    /// A client that is gone before its call starts: nobody waits for it, so it does not start.
    func testACallOfAClientThatHasLeftIsNotStarted() async throws {
        for _ in 0..<20 {
            let stream = try place.connect()
            try stream.write(try message(1).line())
        }
        backend.release(1)
        let answer = await outcome(ask(message(2)))
        XCTAssertEqual(answer, .answered(.result("sent to 2")))
        try await eventually { !self.relay.isRunning }
        XCTAssertEqual(backend.started.count, backend.ended.count)
    }

    /// Only the end of the connection cancels a call, not something more on it.
    func testMoreInputDoesNotCancelACall() async throws {
        backend.hold(1)
        let stream = try place.connect()
        try stream.write(try message(1).line())
        try await eventually { self.backend.started == [1] }
        try stream.write(Data("more\n".utf8))
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(backend.ended, [])
        backend.release(1)
        let answer = try await answer(on: stream)
        XCTAssertEqual(answer, .result("sent to 1"))
    }

    // spectra-scenario: telegram-sync-process / A field the sync process does not know / one in the request and one in the call
    func testUnknownFieldsAreIgnored() async throws {
        let stream = try place.connect()
        try stream.write(Data((#"{"kind":"call","later":1,"call":{"send_message":{"chat_id":5,"text":"x","timeout_seconds":60,"later":[2]}}}"# + "\n").utf8))
        _ = try await answer(on: stream)
        XCTAssertEqual(backend.started, [5])
    }

    // spectra-scenario: telegram-sync-process / A request over the size limit / a text of 1,048,576 bytes
    func testARequestOverTheLimitIsNotSentAndSaysSo() async throws {
        let long = SyncRequest.call(.sendMessage(chatId: 1, text: String(repeating: "x", count: 1 << 20), replyToMessageId: nil,
                                                 timeoutSeconds: 60))
        let outcome = await outcome(ask(long))
        guard case .notTaken(let reason) = outcome else { return XCTFail("\(String(describing: outcome))") }
        XCTAssertTrue(reason.contains("1048576 bytes") && reason.contains("nothing was done"), reason)
        XCTAssertEqual(backend.started, [])
    }

    // spectra-scenario: telegram-sync-process / A call that is not taken / what the socket refuses
    func testAnUnknownCallAndABrokenRuleRunNothing() async throws {
        let rows: [(String, SyncAnswer)] = [
            (#"{"kind":"call","call":{"log_out":{}}}"#, .refused("the kind of the request is unknown")),
            (#"{"kind":"call","call":{"future_call":{"chat_id":1}}}"#, .refused("the kind of the request is unknown")),
            (#"{"kind":"call","call":{"get_me":{},"future_call":{}}}"#, .refused("the request cannot be read")),
            (#"{"kind":"call","call":{"send_document":{"chat_id":1,"paths":["/etc/hosts"],"timeout_seconds":60}}}"#, .refused("the request cannot be read")),
            (#"{"kind":"call","call":{}}"#, .refused("the request cannot be read")),
            (#"{"kind":"call","call":{"get_me":{},"get_chat":{"chat_id":1}}}"#, .refused("the request cannot be read")),
            (#"{"kind":"call","call":{"send_message":{"chat_id":1,"timeout_seconds":60}}}"#, .refused("the request cannot be read")),
            (#"{"kind":"call"}"#, .refused("the request cannot be read")),
            (#"{"kind":"calls","call":{"get_me":{}}}"#, .refused("the kind of the request is unknown")),
            (#"{"kind":"call","call":{"mark_as_read":{"chat_id":1,"message_ids":[]}}}"#, .failure("message_ids is required")),
        ]
        for (json, answer) in rows {
            let stream = try place.connect()
            try stream.write(Data((json + "\n").utf8))
            let got = try await self.answer(on: stream)
            XCTAssertEqual(got, answer, json)
        }
        XCTAssertEqual(backend.started, [])
    }

    func testAfterTheEndARunningCallIsAnsweredAndNoneIsTaken() async throws {
        backend.hold(1)
        let running = ask(message(1))
        try await eventually { self.backend.started == [1] }
        let connected = try place.connect()
        relay.stopAccepting()
        XCTAssertTrue(relay.isRunning)
        XCTAssertFalse(relay.hasEnded)
        // When the listener went before the connection was seen, nobody has accepted it and writing fails.
        try? connected.write(try message(2).line())
        let late = try await answer(on: connected)
        if let late { XCTAssertEqual(late, .refused("the sync process is releasing TDLib")) }
        backend.release(1)
        let answer = await outcome(running)
        XCTAssertEqual(answer, .answered(.result("sent to 1")))
        try await eventually { self.relay.hasEnded }
        XCTAssertEqual(backend.started, [1])
    }

    func testAbandonedCallsAreLost() async throws {
        backend.hold(1)
        backend.hold(2)
        let sends = [ask(message(1)), ask(message(2))]
        try await eventually { Set(self.backend.started) == [1, 2] }
        relay.stopAccepting()
        relay.abandon()
        let outcomes = [await outcome(sends[0]), await outcome(sends[1])]
        XCTAssertEqual(outcomes, [.lost, .lost])
        try await eventually { self.relay.hasEnded }
        XCTAssertEqual(backend.finished, [])
    }
}
