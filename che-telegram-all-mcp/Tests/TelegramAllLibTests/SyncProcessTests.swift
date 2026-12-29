import XCTest
@testable import TelegramAllLib

/// The main loop of the resident sync process (PsychQuant/che-msg#62), with a fake TDLib, a clock that only moves
/// when the loop sleeps, and the lock and the state file in a private directory.
final class SyncProcessTests: XCTestCase {
    /// TDLib as the loop sees it.
    private final class FakeTDLib: SyncClient, @unchecked Sendable {
        var state: TDLibClient.AuthState
        var closes = true
        private(set) var closeCalls = 0
        var onClose: () -> Void = {}
        init(_ state: TDLibClient.AuthState) { self.state = state }
        func getAuthState() -> TDLibClient.AuthState { state }
        func close(timeout: TimeInterval) async -> Bool {
            closeCalls += 1
            onClose()
            return closes
        }
    }

    /// Everything around one sync process. `beats` holds what the state file said each time the loop went to
    /// sleep, with the seconds since the start. Unchecked: only the loop uses it while it runs.
    private final class World: @unchecked Sendable {
        let cache: URL
        private(set) lazy var syncState = TDLibSyncState(clock: { [unowned self] in self.uptime })
        var uptime: TimeInterval = 0
        var beats: [(at: TimeInterval, state: SyncProcessState?)] = []
        var opened: [TimeInterval] = []
        var log: [String] = []
        var userVersionReads = 0
        /// Whether the client says that it has closed, which the state file must not depend on.
        var recordsClose = true
        /// The clients handed out, one per open; an error to throw is a client that is nil.
        var clients: [FakeTDLib?] = []
        /// What TDLib reports as soon as it is open.
        var firstConnectionState: String?
        /// Runs when the loop goes to sleep, before the time passes.
        var onSleep: (World) -> Void = { _ in }
        /// The loop is told to end once this much time has passed.
        var endAt: TimeInterval = 0

        init(cache: URL) {
            self.cache = cache
        }

        var file: SyncStateFile { SyncStateFile(cacheDirectory: cache) }

        func process(pid: Int32 = 4242) -> SyncProcess<FakeTDLib> {
            let clock = SyncClock(date: { Date(timeIntervalSince1970: 1_800_000_000 + self.uptime) }, uptime: { self.uptime },
                                  sleep: { seconds in
                self.beats.append((self.uptime, self.file.read()))
                self.onSleep(self)
                self.uptime += seconds
                // The loop's own task, so the end comes at the same point in every run.
                if self.uptime >= self.endAt { withUnsafeCurrentTask { $0?.cancel() } }
            })
            return SyncProcess(lock: TDLibProcessLock(cacheDirectory: cache, pid: pid, log: { _ in }), pid: pid,
                               tdlib: (version: "1.8.60", commit: "cb863c16"), syncState: syncState,
                               userVersion: { self.userVersionReads += 1; return 14 }, clock: clock,
                               log: { self.log.append($0) }, open: {
                self.opened.append(self.uptime)
                guard let client = self.clients[self.opened.count - 1] else {
                    throw TelegramAPICredentials.Missing(credential: .id, reason: "is not stored")
                }
                self.syncState.tdlibOpened()
                if let state = self.firstConnectionState { self.syncState.record(state) }
                let onClose = client.onClose
                client.onClose = { onClose(); if client.closes, self.recordsClose { self.syncState.tdlibClosed() } }
                return client
            })
        }

        /// Runs the loop for `seconds`, then ends it; what `run` returned.
        func run(for seconds: TimeInterval, pid: Int32 = 4242) async -> Bool {
            endAt = seconds
            let process = process(pid: pid)
            return await Task { await process.run() }.value
        }

        var statuses: [SyncProcessState.Status?] { beats.map(\.state?.status) }
    }

    private func world(_ clients: FakeTDLib?...) throws -> World {
        let world = World(cache: try SyncFixture.directory(for: self))
        world.clients = clients
        return world
    }

    // MARK: - Holding TDLib

    // spectra-scenario: telegram-sync-process / A session holds TDLib when the sync process starts / two tries before the lock is free
    func testItOpensTDLibOnlyOnceTheOtherProcessHasReleasedIt() async throws {
        let world = try world(FakeTDLib(.ready))
        let release = try SyncFixture.holdLock(in: world.cache, asPid: 777, for: self)
        world.onSleep = { if $0.beats.count == 2 { release() } }
        _ = await world.run(for: 25)
        XCTAssertEqual(world.opened, [20])
        XCTAssertEqual(world.statuses, [nil, nil, .syncing], "without the lock it writes nothing")
        XCTAssertEqual(world.log.filter { $0.contains("777") }.count, 1, "said once, not at every try: \(world.log)")
    }

    // spectra-scenario: telegram-sync-process / Heartbeat while TDLib is held / a connection that comes up
    func testItWritesAHeartbeatWhileItHoldsTDLib() async throws {
        let client = FakeTDLib(.ready)
        let world = try world(client)
        world.onSleep = { world in
            XCTAssertEqual(client.closeCalls, 0)
            XCTAssertFalse(SyncFixture.lockIsFree(in: world.cache))
            world.syncState.record("connectionStateReady")
        }
        world.firstConnectionState = "connectionStateUpdating"
        _ = await world.run(for: 30)

        XCTAssertEqual(world.beats.map(\.at), [0, 10, 20])
        XCTAssertEqual(world.beats.map(\.state?.heartbeatAt), [1_800_000_000, 1_800_000_010, 1_800_000_020])
        XCTAssertEqual(world.beats.map(\.state?.connectionState), ["connectionStateUpdating", "connectionStateReady", "connectionStateReady"])
        XCTAssertEqual(world.opened, [0])
        XCTAssertEqual(world.beats[0].state?.userVersion, 14)
        XCTAssertEqual(world.beats[0].state?.authorizationState, "ready")
        XCTAssertEqual(world.userVersionReads, 1, "read once for each time TDLib is opened")
    }

    // spectra-scenario: telegram-sync-process / A second sync process / the first one's file is left alone
    func testASecondSyncProcessLeavesTheStateFileOfTheFirstAlone() async throws {
        let world = try world()
        try SyncFixture.holdLock(in: world.cache, asPid: 4242, for: self)
        try world.file.write(SyncFixture.state(pid: 4242))
        let before = try Data(contentsOf: world.file.url)
        let closed = await world.run(for: 30, pid: 5151)
        XCTAssertTrue(closed)
        XCTAssertEqual(world.beats.count, 3)
        XCTAssertEqual(world.opened, [])
        XCTAssertEqual(try Data(contentsOf: world.file.url), before)
    }

    // MARK: - A login is needed

    // spectra-scenario: telegram-sync-process / Not logged in / a login made in the meantime
    func testItReleasesTDLibWhileALoginIsNeeded() async throws {
        let loggedOut = FakeTDLib(.waitingForPhoneNumber)
        let world = try world(loggedOut, FakeTDLib(.ready))
        loggedOut.onClose = { [cache = world.cache] in XCTAssertFalse(SyncFixture.lockIsFree(in: cache), "the lock is released after the close") }
        world.onSleep = { world in
            if world.uptime < 300 { XCTAssertTrue(SyncFixture.lockIsFree(in: world.cache), "at \(world.uptime)") }
        }
        _ = await world.run(for: 305)

        XCTAssertEqual(world.opened, [0, 300])
        XCTAssertEqual(loggedOut.closeCalls, 1)
        XCTAssertEqual(world.statuses, [.needsLogin, .syncing])
        let waiting = try XCTUnwrap(world.beats.first?.state)
        XCTAssertEqual(waiting.heartbeatAt, 1_800_000_000)
        XCTAssertEqual(waiting.authorizationState, "waitingForPhoneNumber")
        XCTAssertNil(waiting.connectionState, "TDLib is closed")
        XCTAssertNil(waiting.userVersion)
    }

    // spectra-scenario: telegram-sync-process / The file of the process that holds TDLib / another one takes the lock during the login wait
    func testItWritesNothingWhileAnotherProcessHasTheLock() async throws {
        let world = try world(FakeTDLib(.waitingForPhoneNumber))
        var written: Data?
        world.onSleep = { world in
            guard written == nil else { return }
            do {
                XCTAssertEqual(world.file.read()?.status, .needsLogin, "written before the lock was released")
                try SyncFixture.holdLock(in: world.cache, asPid: 5151, for: self)
                try world.file.write(SyncFixture.state(pid: 5151))
                written = try Data(contentsOf: world.file.url)
            } catch { XCTFail("\(error)") }
        }
        let closed = await world.run(for: 325)
        XCTAssertTrue(closed)
        XCTAssertEqual(world.beats.map(\.at), [0, 300, 310, 320], "the login wait, then three tries")
        XCTAssertEqual(try Data(contentsOf: world.file.url), written)
    }

    // spectra-scenario: telegram-sync-process / TDLib cannot be given up / a close that hangs while a login is needed
    func testItEndsWhenTDLibDoesNotCloseForALogin() async throws {
        let hanging = FakeTDLib(.waitingForPhoneNumber)
        hanging.closes = false
        let world = try world(hanging)
        let closed = await world.run(for: 1000)
        XCTAssertFalse(closed)
        XCTAssertEqual(world.uptime, 0, "it does not go into the login wait")
        XCTAssertEqual(world.opened, [0])
        XCTAssertEqual(world.file.read()?.status, .stopped)
        XCTAssertFalse(SyncFixture.lockIsFree(in: world.cache), "only the end of the process frees the lock")
        XCTAssertTrue(world.log.contains { $0.contains("within 30 s") }, "\(world.log)")
        XCTAssertTrue(world.log.contains { $0.contains("ends with an error") }, "\(world.log)")
    }

    /// `UInt64` of a negative number would end the process.
    func testASleepOfNegativeLengthReturnsAtOnce() async {
        await SyncClock().sleep(-1)
    }

    // spectra-scenario: telegram-sync-process / The account is logged out while the sync process runs / TDLib closes itself
    func testItReleasesTDLibWhenTheAccountIsLoggedOut() async throws {
        let client = FakeTDLib(.ready)
        let world = try world(client)
        world.onSleep = { if $0.uptime == 10 { client.state = .closed } }
        _ = await world.run(for: 25)
        XCTAssertEqual(world.statuses, [.syncing, .syncing, .needsLogin])
        XCTAssertEqual(world.beats.last?.at, 20)
        XCTAssertEqual(world.beats.last?.state?.authorizationState, "closed")
        XCTAssertTrue(SyncFixture.lockIsFree(in: world.cache))
    }

    /// Opening TDLib takes a moment in which it has no authorization state to judge yet.
    func testItGivesTDLibTimeToGetPastItsParameters() async throws {
        let client = FakeTDLib(.waitingForParameters)
        let world = try world(client)
        world.onSleep = { if $0.uptime >= 5 { client.state = .ready } }
        _ = await world.run(for: 20)
        XCTAssertEqual(world.opened, [0])
        XCTAssertEqual(client.closeCalls, 1, "only at the end")
        XCTAssertEqual(world.beats.first?.state?.authorizationState, "waitingForParameters", "a heartbeat from the start")
        XCTAssertEqual(world.beats.last?.state?.authorizationState, "ready")
    }

    func testTDLibThatStaysWithoutParametersIsReleasedAfterAMinute() async throws {
        let client = FakeTDLib(.waitingForParameters)
        let world = try world(client)
        _ = await world.run(for: 75)
        XCTAssertEqual(client.closeCalls, 1)
        let first = try XCTUnwrap(world.beats.first { $0.state?.status == .needsLogin })
        XCTAssertEqual(first.at, 60, accuracy: 0.2)
        let gaps = zip(world.beats.dropFirst(), world.beats).map { ($0.state?.heartbeatAt ?? 0) - ($1.state?.heartbeatAt ?? 0) }
        XCTAssertLessThanOrEqual(try XCTUnwrap(gaps.max()), 11, "heartbeats go on while it waits")
    }

    /// For example, no API credentials: nothing was opened, so nothing is closed.
    func testAnOpenThatFailsIsTreatedAsALoginThatIsNeeded() async throws {
        let world = try world(nil, nil)
        _ = await world.run(for: 305)
        XCTAssertEqual(world.opened, [0, 300])
        XCTAssertEqual(Set(world.statuses), [.needsLogin])
        XCTAssertEqual(world.beats.first?.state?.authorizationState, "waitingForParameters")
        XCTAssertEqual(world.log.filter { $0.contains("TELEGRAM_API_ID") }.count, 1, "the same reason is said once: \(world.log)")
        XCTAssertTrue(SyncFixture.lockIsFree(in: world.cache))
    }

    // spectra-scenario: telegram-sync-process / The last record before the lock is released / a connection that was up
    func testTheLastRecordHasNoConnectionState() async throws {
        for (state, status) in [(TDLibClient.AuthState.ready, SyncProcessState.Status.stopped), (.waitingForPhoneNumber, .needsLogin)] {
            let world = try world(FakeTDLib(state))
            world.firstConnectionState = "connectionStateReady"
            world.recordsClose = false
            _ = await world.run(for: 5)
            XCTAssertEqual(world.file.read()?.status, status)
            XCTAssertNil(world.file.read()?.connectionState, "TDLib is closed")
        }
    }

    // MARK: - The end

    func testAnEndDuringTheCloseForALoginIsRecordedAsStopped() async throws {
        let loggedOut = FakeTDLib(.waitingForPhoneNumber)
        let world = try world(loggedOut)
        world.endAt = 1000
        let process = world.process()
        let (gate, open) = AsyncStream<Void>.makeStream()
        let task = Task {
            for await _ in gate {}
            return await process.run()
        }
        loggedOut.onClose = { task.cancel() }
        open.finish()
        let closed = await task.value
        XCTAssertTrue(closed)
        XCTAssertEqual(world.opened, [0])
        XCTAssertEqual(world.file.read()?.status, .stopped, "it does not try again")
        XCTAssertNil(world.file.read()?.authorizationState)
        XCTAssertTrue(SyncFixture.lockIsFree(in: world.cache))
    }

    // spectra-scenario: telegram-sync-process / Ended while TDLib is open / a clean end and a close that hangs
    func testItEndsWithTDLibClosed() async throws {
        let client = FakeTDLib(.ready)
        let clean = try world(client)
        clean.firstConnectionState = "connectionStateReady"
        client.onClose = { [cache = clean.cache] in XCTAssertFalse(SyncFixture.lockIsFree(in: cache)) }
        let closed = await clean.run(for: 15)
        XCTAssertTrue(closed)
        XCTAssertEqual(client.closeCalls, 1)
        XCTAssertEqual(clean.file.read()?.status, .stopped)
        XCTAssertNil(clean.file.read()?.connectionState)
        XCTAssertTrue(SyncFixture.lockIsFree(in: clean.cache))

        let hanging = FakeTDLib(.ready)
        hanging.closes = false
        let stuck = try world(hanging)
        let stuckClosed = await stuck.run(for: 15)
        XCTAssertFalse(stuckClosed)
        XCTAssertEqual(stuck.file.read()?.status, .stopped)
        XCTAssertTrue(stuck.log.contains { $0.contains("within 30 s") }, "\(stuck.log)")
        XCTAssertFalse(SyncFixture.lockIsFree(in: stuck.cache))

        let waiting = try world()
        try SyncFixture.holdLock(in: waiting.cache, asPid: 777, for: self)
        let waitingClosed = await waiting.run(for: 15)
        XCTAssertTrue(waitingClosed)
        XCTAssertNil(waiting.file.read(), "it never held TDLib")
        XCTAssertEqual(waiting.opened, [])
    }

    func testAStateFileThatCannotBeWrittenDoesNotEndTheProcess() async throws {
        let world = try world(FakeTDLib(.ready))
        try FileManager.default.createDirectory(at: world.file.url.appendingPathComponent("inside"), withIntermediateDirectories: true)
        let closed = await world.run(for: 30)
        XCTAssertTrue(closed)
        XCTAssertEqual(world.beats.count, 3)
        XCTAssertEqual(world.log.filter { $0.contains("state file") }.count, 1, "said once: \(world.log)")
    }
}
