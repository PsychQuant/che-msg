import XCTest
@testable import TelegramAllLib

/// The sync process while it runs archives for others (PsychQuant/che-msg#62): a fake TDLib and a fake archive, a
/// real socket in a private directory, and a clock that only moves when the process sleeps.
final class SyncProcessRelayTests: XCTestCase {
    private final class FakeTDLib: SyncClient, @unchecked Sendable {
        var state = TDLibClient.AuthState.ready
        var onClose: () -> Void = {}
        func getAuthState() -> TDLibClient.AuthState { state }
        func close(timeout: TimeInterval) async -> Bool { onClose(); return true }
    }

    private final class World: @unchecked Sendable {
        let cache: URL
        let backend = FakeBackend()
        let client = FakeTDLib()
        var uptime: TimeInterval = 0
        var log: [String] = []
        private(set) var process: SyncProcess<FakeTDLib>?
        /// When the state file was written while an archive ran, by its heartbeat.
        var beatsDuringArchives: Set<Int64> = []
        /// Runs when the process goes to sleep, before the time passes.
        var onSleep: (World) async throws -> Void = { _ in }

        init(cache: URL) { self.cache = cache }

        var socket: SyncSocket { SyncSocket(cacheDirectory: cache) }
        var socketIsThere: Bool { FileManager.default.fileExists(atPath: socket.url.path) }

        func start() -> Task<Bool, Never> {
            let clock = SyncClock(date: { Date(timeIntervalSince1970: 1_800_000_000 + self.uptime) }, uptime: { self.uptime },
                                  sleep: { seconds in
                if self.backend.started != self.backend.finished, let beat = SyncStateFile(cacheDirectory: self.cache).read() {
                    self.beatsDuringArchives.insert(beat.heartbeatAt)
                }
                do { try await self.onSleep(self) } catch { XCTFail("\(error)") }
                self.uptime += seconds
            })
            let process = SyncProcess(lock: TDLibProcessLock(cacheDirectory: cache, pid: 4242, log: { _ in }), pid: 4242,
                                      tdlib: (version: "1.8.60", commit: "cb863c16"), syncState: TDLibSyncState(),
                                      userVersion: { 14 }, clock: clock, log: { self.log.append($0) },
                                      archive: { [backend] in try await backend.run($1) }, open: { self.client })
            self.process = process
            return Task { await process.run() }
        }

        func ask(_ chatId: Int64) -> Task<SyncRelayClient.Outcome, Never> {
            hand(.archive(.init(chatId: chatId, outputDir: cache, utcOffset: "+08:00")))
        }

        func send(_ chatId: Int64) -> Task<SyncRelayClient.Outcome, Never> {
            hand(.call(.sendMessage(chatId: chatId, text: "to \(chatId)", replyToMessageId: nil, timeoutSeconds: 60)))
        }

        private func hand(_ request: SyncRequest) -> Task<SyncRelayClient.Outcome, Never> {
            Task { [socket] in await SyncRelayClient.ask(request, at: socket) }
        }
    }

    private func world() throws -> World { World(cache: try SyncFixture.shortDirectory(for: self)) }

    // spectra-scenario: telegram-sync-process / A long archive / an archive of 90 seconds
    func testHeartbeatsGoOnDuringALongArchive() async throws {
        let world = try world()
        world.backend.hold(777)
        var asked: Task<SyncRelayClient.Outcome, Never>?
        world.onSleep = { world in
            if asked == nil {
                asked = world.ask(777)
                try await eventually { world.backend.started == [777] }
            }
            if world.uptime >= 90, world.backend.finished.isEmpty {
                world.backend.release(777)
                _ = await asked?.value
                // The relay ends a little later, on another thread, for which this clock does not wait.
                try await Task.sleep(nanoseconds: 100_000_000)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        let closed = await world.start().value
        XCTAssertTrue(closed)
        let outcome = await asked?.value
        XCTAssertEqual(outcome, .answered(.result("archive 777")))
        XCTAssertGreaterThanOrEqual(world.beatsDuringArchives.count, 9)
    }

    // spectra-scenario: telegram-sync-process / The sync process ends while it archives / an archive that ends in time and one that does not
    func testTheEndWaitsFiveSecondsForTheRunningArchive() async throws {
        for endsInTime in [true, false] {
            let world = try world()
            world.backend.hold(777)
            var running: Task<SyncRelayClient.Outcome, Never>?, waiting: Task<SyncRelayClient.Outcome, Never>?
            var endedAt: TimeInterval?, closedAt: TimeInterval?, finishedAtClose: [Int64] = []
            world.client.onClose = {
                closedAt = world.uptime
                finishedAtClose = world.backend.finished
                XCTAssertFalse(world.socketIsThere, "nobody can hand over a request any more")
                XCTAssertFalse(SyncFixture.lockIsFree(in: world.cache))
            }
            world.onSleep = { world in
                guard let ended = endedAt else {
                    running = world.ask(777)
                    try await eventually { world.backend.started == [777] }
                    waiting = world.ask(888)
                    try await eventually { await world.process?.waitingRequests == 1 }
                    endedAt = world.uptime + 10
                    withUnsafeCurrentTask { $0?.cancel() }
                    return
                }
                if closedAt != nil {
                    try await eventually { world.backend.ended == [777] }
                    // The relay ends a little later, on other threads, for which the clock of this test does not wait.
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                if endsInTime, world.uptime >= ended + 2, world.backend.finished.isEmpty {
                    world.backend.release(777)
                    _ = await running?.value
                }
            }
            let closed = await world.start().value
            XCTAssertTrue(closed)
            let refused = await waiting?.value
            XCTAssertEqual(refused, .notTaken("it refused the request: the sync process is releasing TDLib"))
            let ended = try XCTUnwrap(endedAt), at = try XCTUnwrap(closedAt)
            if endsInTime {
                let outcome = await running?.value
                XCTAssertEqual(outcome, .answered(.result("archive 777")))
                XCTAssertEqual(finishedAtClose, [777])
                XCTAssertLessThan(at - ended, 3)
            } else {
                XCTAssertEqual(at - ended, 5, accuracy: 0.2)
                XCTAssertEqual(finishedAtClose, [])
                let outcome = await running?.value
                XCTAssertEqual(outcome, .lost, "its client does not wait for ever")
                XCTAssertEqual(world.backend.finished, [], "it was cancelled")
                XCTAssertEqual(world.backend.ended, [777])
            }
            XCTAssertTrue(SyncFixture.lockIsFree(in: world.cache))
        }
    }

    // spectra-scenario: telegram-sync-process / TDLib cannot be given up / a request that does not end when it is cancelled
    func testARequestThatDoesNotEndKeepsTheLockAndEndsTheProcess() async throws {
        for isTold in [true, false] {
            let world = try world()
            world.backend.ignoresCancellation = true
            world.backend.hold(777)
            var running: Task<SyncRelayClient.Outcome, Never>?
            var closedAt: TimeInterval?
            world.client.onClose = { closedAt = world.uptime }
            world.onSleep = { world in
                guard running == nil else { return }
                running = world.ask(777)
                try await eventually { world.backend.started == [777] }
                if isTold { withUnsafeCurrentTask { $0?.cancel() } } else { world.client.state = .waitingForPhoneNumber }
            }
            let closed = await world.start().value
            XCTAssertFalse(closed)
            XCTAssertEqual(world.uptime - (try XCTUnwrap(closedAt)), 2, accuracy: 0.2)
            let outcome = await running?.value
            XCTAssertEqual(outcome, .lost)
            XCTAssertFalse(SyncFixture.lockIsFree(in: world.cache), "the request could still write files")
            XCTAssertEqual(SyncStateFile(cacheDirectory: world.cache).read()?.status, .stopped)
            XCTAssertTrue(world.log.contains { $0.contains("did not end") }, "\(world.log)")
            world.backend.release(777)
            try await eventually { world.backend.ended == [777] }
        }
    }

    // spectra-scenario: telegram-sync-process / The sync process ends while a call runs / a send that ends in time and one that does not end
    func testTheEndWaitsFiveSecondsForARunningCallAndThenReleasesTDLib() async throws {
        for endsInTime in [true, false] {
            let world = try world()
            world.backend.ignoresCancellation = true
            world.backend.hold(1)
            var running: Task<SyncRelayClient.Outcome, Never>?
            var endedAt: TimeInterval?, closedAt: TimeInterval?
            world.client.onClose = { closedAt = world.uptime }
            world.onSleep = { world in
                guard let ended = endedAt else {
                    running = world.send(1)
                    try await eventually { world.backend.started == [1] }
                    endedAt = world.uptime + 10
                    withUnsafeCurrentTask { $0?.cancel() }
                    return
                }
                if endsInTime, world.uptime >= ended + 2, world.backend.finished.isEmpty {
                    world.backend.release(1)
                    _ = await finished(within: 20) { [running] in await running?.value }
                    // The relay forgets the call a little later, on another thread, for which this clock does not wait.
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
            }
            let run = world.start()
            let closed = await finished(within: 60) { await run.value }
            XCTAssertEqual(closed, true, "without TDLib the call can do nothing any more, so it does not keep the lock")
            XCTAssertTrue(SyncFixture.lockIsFree(in: world.cache))
            let outcome = await finished(within: 20) { [running] in await running?.value } ?? nil
            let waited = try XCTUnwrap(closedAt) - (try XCTUnwrap(endedAt))
            if endsInTime {
                XCTAssertEqual(outcome, .answered(.result("sent to 1")))
                XCTAssertLessThan(waited, 3)
            } else {
                XCTAssertEqual(outcome, .lost)
                XCTAssertEqual(waited, 5, accuracy: 0.2)
                XCTAssertEqual(world.uptime, try XCTUnwrap(closedAt), accuracy: 0.05, "nothing is waited for after the close")
            }
            world.backend.release(1)
            try await eventually { world.backend.ended == [1] }
        }
    }

    // spectra-scenario: telegram-sync-process / TDLib stops being authorized while requests are there / TDLib that closes for 3 seconds
    func testNoRequestIsTakenOnceTDLibIsNoLongerAuthorized() async throws {
        let world = try world()
        world.backend.hold(777)
        var running: Task<SyncRelayClient.Outcome, Never>?, waiting: Task<SyncRelayClient.Outcome, Never>?
        world.onSleep = { world in
            if running == nil {
                running = world.ask(777)
                try await eventually { world.backend.started == [777] }
                waiting = world.ask(888)
                try await eventually { await world.process?.waitingRequests == 1 }
                world.client.state = .closing
            } else if world.client.state == .closing {
                XCTAssertFalse(world.socketIsThere, "at \(world.uptime)")
                let waitingRequests = await world.process?.waitingRequests
                XCTAssertEqual(waitingRequests, 0)
                if world.uptime >= 13 {
                    world.client.state = .closed
                    world.backend.release(777)
                    try await eventually { world.backend.ended == [777] }
                }
            } else { withUnsafeCurrentTask { $0?.cancel() } }
        }
        let closed = await world.start().value
        XCTAssertTrue(closed)
        let refused = await waiting?.value, answered = await running?.value
        XCTAssertEqual(refused, .notTaken("it refused the request: the sync process is releasing TDLib"))
        XCTAssertEqual(answered, .answered(.result("archive 777")))
    }

    // spectra-scenario: telegram-sync-process / TDLib is authorized again without having closed / the request of before still runs
    func testTheSocketIsThereAgainWhenTDLibIsAuthorizedAgain() async throws {
        let world = try world()
        world.backend.hold(777)
        var running: Task<SyncRelayClient.Outcome, Never>?, next: Task<SyncRelayClient.Outcome, Never>?
        world.onSleep = { world in
            if running == nil {
                running = world.ask(777)
                try await eventually { world.backend.started == [777] }
                world.client.state = .waitingForParameters
            } else if world.client.state == .waitingForParameters {
                XCTAssertFalse(world.socketIsThere)
                world.client.state = .ready
            } else if world.backend.ended.isEmpty {
                XCTAssertFalse(world.socketIsThere, "the request of before still runs")
                world.backend.release(777)
                _ = await running?.value
            } else if next == nil, world.socketIsThere || world.uptime > 60 {
                next = world.ask(888)
                _ = await next?.value
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        let closed = await world.start().value
        XCTAssertTrue(closed)
        let first = await running?.value, second = await next?.value
        XCTAssertEqual(first, .answered(.result("archive 777")))
        XCTAssertEqual(second, .answered(.result("archive 888")))
        XCTAssertEqual(world.backend.mostAtOnce, 1)
    }

    /// Without a login there is nothing to archive with, and a session has to be able to log in.
    func testTheSocketIsThereOnlyWhileTDLibIsLoggedIn() async throws {
        let world = try world()
        var seen: [(TimeInterval, Bool)] = []
        world.onSleep = { world in
            seen.append((world.uptime, world.socketIsThere))
            world.client.state = world.uptime < 10 ? .waitingForPhoneNumber : .ready
            if world.uptime >= 310 { withUnsafeCurrentTask { $0?.cancel() } }
        }
        _ = await world.start().value
        XCTAssertEqual(seen.first?.1, true)
        XCTAssertTrue(seen.filter { $0.0 >= 10 && $0.0 < 310 }.allSatisfy { !$0.1 }, "\(seen)")
        XCTAssertEqual(seen.first { $0.0 >= 310 }?.1, true, "there again after the login")
        XCTAssertFalse(world.socketIsThere)
    }

    func testWithoutASocketItGoesOnAndSaysWhy() async throws {
        let world = try world()
        let elsewhere = world.cache.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: world.socket.directory, withDestinationURL: elsewhere)
        var there: [Bool] = []
        world.onSleep = { world in
            there.append(world.socketIsThere)
            if there.count == 3 { try FileManager.default.removeItem(at: world.socket.directory) }
            if there.count == 4 { withUnsafeCurrentTask { $0?.cancel() } }
        }
        _ = await world.start().value
        XCTAssertEqual(there, [false, false, false, true], "tried again at each heartbeat")
        XCTAssertEqual(world.log.filter { $0.contains("symbolic link") }.count, 1, "\(world.log)")
    }
}
