import XCTest
@testable import TelegramAllLib

/// The sync process while it runs archives for others (PsychQuant/che-msg#62): a fake TDLib and a fake archive, a
/// real socket in a private directory, and a clock that only moves when the process sleeps.
final class SyncProcessRelayTests: XCTestCase {
    private final class FakeTDLib: SyncClient {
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
            return Task { await process.run() }
        }

        func ask(_ chatId: Int64) -> Task<SyncRelayClient.Outcome, Never> {
            let request = SyncRequest.archive(.init(chatId: chatId, outputDir: cache, utcOffset: "+08:00"))
            return Task { [socket] in await SyncRelayClient.ask(request, at: socket) }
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
                try await eventually { world.backend.finished == [777] }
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
                // As TDLib does: what still runs ends with an error, here once the process would be gone.
                XCTAssertFalse(world.socketIsThere, "nobody can hand over a request any more")
            }
            world.onSleep = { world in
                guard let ended = endedAt else {
                    running = world.ask(777)
                    try await eventually { world.backend.started == [777] }
                    waiting = world.ask(888)
                    try await Task.sleep(nanoseconds: 50_000_000)
                    endedAt = world.uptime + 10
                    withUnsafeCurrentTask { $0?.cancel() }
                    return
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
                world.backend.release(777)   // the process would be gone by now
                _ = await running?.value
            }
        }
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
