import XCTest
@testable import TelegramAllLib

/// What `telegram-all sync status` says (PsychQuant/che-msg#62).
final class SyncAgentStatusTests: SyncAgentTestCase {
    // spectra-scenario: telegram-sync-process / Status / what status says
    func testWhatStatusSays() throws {
        let nothing = status(nil)
        XCTAssertTrue(nothing.contains("agent: not installed") && nothing.contains("no state file"), nothing)

        let program = directory.appendingPathComponent("telegram-all").path
        try Data().write(to: URL(fileURLWithPath: program))
        _ = try write(executable: program)
        let unloaded = status(state(.needsLogin, age: 3))
        for part in ["installed, not loaded", "a login is needed", "telegram-all auth-phone", log.path] {
            XCTAssertTrue(unloaded.contains(part), unloaded)
        }

        launchd.isLoaded = true
        let running = status(state(.syncing, age: 3, connection: "connectionStateReady"), holder: 4242)
        for part in ["installed, loaded", program, "syncing", "3 s", "connectionStateReady", "TDLib: held by the sync process (PID 4242)"] {
            XCTAssertTrue(running.contains(part), running)
        }
        XCTAssertFalse(running.contains("does not seem to run") || running.contains("no longer"), running)
        let silent = status(state(.syncing, age: 400, connection: "connectionStateReady"))
        XCTAssertTrue(silent.contains("installed") && silent.contains("does not seem to run") && silent.contains("400 s"), silent)
        XCTAssertEqual(acts, [], "status only looks")
        XCTAssertEqual(launchd.events, [], "and says nothing but its answer")
    }

    // spectra-scenario: telegram-sync-process / Status while the sync process waits / who holds TDLib and whether launchd runs the agent
    func testStatusSaysTheOtherThingsAUserHasToKnow() throws {
        launchd.isLoaded = true
        for last in [nil, state(.syncing, age: 400), state(.needsLogin, age: 400), state(.stopped, age: 3)] {
            let waiting = status(last, holder: 5151)
            XCTAssertTrue(waiting.contains("sync process: waiting until process 5151 has released TDLib"), waiting)
            XCTAssertTrue(waiting.contains("held by process 5151"), waiting)
            XCTAssertEqual(waiting.contains("last recorded state: "), last != nil, waiting)
        }
        // The login wait has no heartbeats.
        XCTAssertTrue(status(state(.needsLogin, age: 299)).contains("a login is needed"))
        XCTAssertTrue(status(state(.needsLogin, age: 361)).contains("does not seem to run"))
        launchd.isLoaded = false
        XCTAssertFalse(status(state(.stopped, age: 3), holder: 5151).contains("waiting"), "nobody runs it")
        let stopped = status(state(.stopped, age: 400))
        XCTAssertTrue(stopped.contains("stopped") && !stopped.contains("does not seem to run"), stopped)

        launchd.isLoaded = true
        XCTAssertTrue(status(nil).contains("telegram-all sync uninstall"), "a loaded job without a file")
        _ = try write(executable: directory.appendingPathComponent("gone").path)
        XCTAssertTrue(status(nil).contains("no longer there"), status(nil))
        try Data("x".utf8).write(to: file)
        XCTAssertTrue(status(nil).contains("did not write"), status(nil))
    }

    // spectra-scenario: telegram-sync-process / A record of a process that does not hold TDLib / what is said of it
    func testARecordWhoseProcessDoesNotHoldTDLibIsOnlyTheLastRecordedState() {
        let retry = "tries again"
        for (record, holder, isLoaded, says, doesNotSay) in [
            (state(.syncing, age: 3, connection: "connectionStateReady"), nil, false, ["last recorded state", "3 s ago", "PID 4242", "syncing"], [retry]),
            (state(.syncing, age: 3), 5151, false, ["last recorded state", "syncing", "held by process 5151"], ["waiting"]),
            (state(.needsLogin, age: 3), nil, false, ["last recorded state", "a login is needed", "telegram-all auth-phone"], [retry]),
            (state(.needsLogin, age: 3), nil, true, ["last recorded state", "a login is needed", retry], []),
            (state(.stopped, age: 3), nil, false, ["last recorded state", "stopped"], [retry]),
            (state(.syncing, age: 3), 4242, false, ["sync process: syncing"], ["last recorded state"]),
        ] as [(SyncProcessState, Int32?, Bool, [String], [String])] {
            launchd.isLoaded = isLoaded
            let text = status(record, holder: holder)
            for part in says { XCTAssertTrue(text.contains(part), "\(part) is not in: \(text)") }
            for part in doesNotSay { XCTAssertFalse(text.contains(part), "\(part) is in: \(text)") }
        }
    }

    // spectra-scenario: telegram-sync-process / Status with a property list that is not the agent's / whether launchd has the job
    func testAForeignPropertyListAndTheLoadedJobAreBothReported() throws {
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        XCTAssertFalse(status(nil).contains("launchd has"), status(nil))
        XCTAssertTrue(status(nil).contains("launchd does not have the job loaded"), status(nil))
        launchd.isLoaded = true
        XCTAssertTrue(status(nil).contains("did not write \(file.path)"), status(nil))
        XCTAssertTrue(status(nil).contains("launchd has the job loaded"), status(nil))
        launchd.printStatus = 5
        XCTAssertTrue(status(nil).contains("did not write \(file.path)"), status(nil))
        XCTAssertTrue(status(nil).contains("status 5"), status(nil))
    }
}
