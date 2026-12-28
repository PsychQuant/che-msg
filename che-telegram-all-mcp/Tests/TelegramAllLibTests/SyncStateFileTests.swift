import Darwin
import os
import XCTest
@testable import TelegramAllLib

/// The state file of the resident sync process (PsychQuant/che-msg#62): what it holds, how it is written, how old
/// its heartbeat is and when it counts. Every test has its own directory and names the time itself.
final class SyncStateFileTests: XCTestCase {
    private var cache: URL!

    override func setUpWithError() throws {
        cache = try SyncFixture.directory(for: self)
    }

    private var file: SyncStateFile { SyncStateFile(cacheDirectory: cache) }

    private func permissions(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    // spectra-scenario: telegram-sync-process / State file written / a synced process
    func testAStateReplacesAnOlderFileWithTheOwnersPermissionsOnly() throws {
        try Data("old".utf8).write(to: file.url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.url.path)

        try file.write(SyncFixture.state())

        XCTAssertEqual(try String(contentsOf: file.url, encoding: .utf8),
                       #"{"authorization_state":"ready","connection_state":"connectionStateReady","heartbeat_at":1800000000,"#
                       + #""pid":4242,"status":"syncing","tdlib_commit":"cb863c16","tdlib_version":"1.8.60","#
                       + #""unsynced_seconds":0,"updating_seconds":0,"user_version":14}"#)
        XCTAssertEqual(try permissions(file.url), 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path), [file.url.lastPathComponent],
                       "no temporary file is left")
        XCTAssertEqual(file.read(), SyncFixture.state())
    }

    /// A field without a value is there as null, so that a reader can tell it from a field it does not know.
    func testValuesThatAreNotKnownAreNull() throws {
        let state = SyncFixture.state(status: .stopped, authorizationState: nil, connectionState: nil, userVersion: nil)
        try file.write(state)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])
        XCTAssertEqual(object.count, 10)
        for field in ["authorization_state", "connection_state", "user_version"] {
            XCTAssertTrue(object[field] is NSNull, field)
        }
        XCTAssertEqual(file.read(), state)
    }

    func testAWriteThatFailsSaysSoAndLeavesNoTemporaryFile() throws {
        // A directory where the file belongs: the rename cannot replace it.
        try FileManager.default.createDirectory(at: file.url.appendingPathComponent("inside"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try file.write(SyncFixture.state()))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path), [file.url.lastPathComponent])
    }

    func testTheDirectoryIsMadeWhenItIsMissing() throws {
        let deeper = SyncStateFile(cacheDirectory: cache.appendingPathComponent("a/b"))
        try deeper.write(SyncFixture.state())
        XCTAssertEqual(deeper.read(), SyncFixture.state())
    }

    // spectra-scenario: telegram-sync-process / Heartbeat too old / the age of a heartbeat
    func testTheAgeOfAHeartbeat() {
        for (heartbeat, now, age, runs) in [(1000, 1000, 0, true), (1000, 1060, 60, true),
                                            (1000, 1061, 61, false), (1000, 990, 0, true), (1000, 940, 0, true),
                                            (1000, 939, .max, false), (.min, 1000, .max, false), (.max, 1000, .max, false)] {
            let state = SyncFixture.state(heartbeatAt: Int64(heartbeat))
            let date = Date(timeIntervalSince1970: TimeInterval(now))
            XCTAssertEqual(state.heartbeatAge(now: date), age, "\(heartbeat) at \(now)")
            XCTAssertEqual(state.seemsToRun(now: date), runs, "\(heartbeat) at \(now)")
        }
    }

    // spectra-scenario: telegram-sync-process / State file that does not count / who holds TDLib
    func testTheFileCountsOnlyWhileItsProcessHoldsTheLock() throws {
        let holder = SyncHolder(cacheDirectory: cache)
        try file.write(SyncFixture.state(pid: 4242))
        XCTAssertNil(holder.current(), "nobody holds TDLib")

        try SyncFixture.holdLock(in: cache, asPid: 4242, for: self)
        XCTAssertEqual(holder.current()?.pid, 4242)
        XCTAssertEqual(holder.state(ofHolder: 4242)?.pid, 4242)

        try file.write(SyncFixture.state(pid: 5151))
        XCTAssertNil(holder.current(), "another process holds TDLib")
        XCTAssertNil(holder.state(ofHolder: 4242))
        XCTAssertNil(holder.state(ofHolder: nil))

        try Data("not JSON".utf8).write(to: file.url)
        XCTAssertNil(holder.current())
        try FileManager.default.removeItem(at: file.url)
        XCTAssertNil(holder.current())
    }
}

/// What the tests of the sync process share.
enum SyncFixture {
    static func directory(for test: XCTestCase) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        test.addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// The same with a short path, for a test with a socket: its path holds 103 bytes at most, and the usual
    /// temporary directory uses up half of them.
    static func shortDirectory(for test: XCTestCase) throws -> URL {
        var template = Array("/tmp/sync.XXXXXX".utf8CString)
        let path = try XCTUnwrap(mkdtemp(&template).map { String(cString: $0) })
        test.addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return URL(fileURLWithPath: path)
    }

    static func state(pid: Int32 = 4242, status: SyncProcessState.Status = .syncing,
                      version: String = "1.8.60", commit: String = "cb863c16",
                      authorizationState: String? = "ready", connectionState: String? = "connectionStateReady",
                      userVersion: Int? = 14, heartbeatAt: Int64 = 1_800_000_000) -> SyncProcessState {
        SyncProcessState(pid: pid, status: status, tdlibVersion: version, tdlibCommit: commit, userVersion: userVersion,
                         authorizationState: authorizationState, connectionState: connectionState,
                         unsyncedSeconds: 0, updatingSeconds: 0, heartbeatAt: heartbeatAt)
    }

    /// Holds the TDLib lock as another process would, through a second open file description, until the test ends
    /// or the returned closure is called.
    @discardableResult
    static func holdLock(in cache: URL, asPid pid: Int32, for test: XCTestCase) throws -> () -> Void {
        let fd = open(cache.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        XCTAssertGreaterThanOrEqual(fd, 0)
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        let owner = cache.appendingPathComponent("che-telegram-all-mcp.tdlib.owner")
        try "\(pid)\n".write(to: owner, atomically: true, encoding: .utf8)
        let held = OSAllocatedUnfairLock(initialState: true)
        let release: @Sendable () -> Void = {
            guard held.withLock({ held in defer { held = false }; return held }) else { return }
            try? FileManager.default.removeItem(at: owner)
            close(fd)
        }
        test.addTeardownBlock { release() }
        return release
    }

    /// Whether another open file description can take the TDLib lock right now.
    static func lockIsFree(in cache: URL) -> Bool {
        let fd = open(cache.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
        flock(fd, LOCK_UN)
        return true
    }
}
