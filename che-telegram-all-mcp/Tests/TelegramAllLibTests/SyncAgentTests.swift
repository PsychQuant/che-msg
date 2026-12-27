import XCTest
@testable import TelegramAllLib

/// Installing and removing the launchd user agent of the sync process (PsychQuant/che-msg#62).
final class SyncAgentTests: SyncAgentTestCase {
    // MARK: - Property list

    // spectra-scenario: telegram-sync-process / Property list / the property list of an installed command
    func testThePropertyListOfAnInstalledCommand() throws {
        setenv("TELEGRAM_API_HASH", "env-hash", 1)
        defer { unsetenv("TELEGRAM_API_HASH") }
        let data = try SyncAgent.propertyList(executable: executable, log: "/logs/sync.log")
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("env-hash"))
        let list = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(list["Label"] as? String, SyncAgent.label)
        XCTAssertEqual(list["ProgramArguments"] as? [String], [executable, "sync", "run"])
        XCTAssertEqual(list["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(list["KeepAlive"] as? Bool, true)
        XCTAssertEqual(list["ExitTimeOut"] as? Int, 40)
        XCTAssertEqual(list["StandardErrorPath"] as? String, "/logs/sync.log")
        XCTAssertEqual(list.count, 6, "nothing else, so no environment variables: \(list.keys.sorted())")
    }

    /// The process needs up to 5 seconds for the request that runs, up to 30 to close TDLib, and 2 more for a request that was cancelled.
    func testLaunchdWaitsLongerThanTheProcessTakesToEnd() {
        XCTAssertGreaterThan(Double(SyncAgent.exitTimeout), SyncProcess<TDLibClient>.requestGrace
            + TDLibLifecycle<TDLibClient>.closeTimeout + SyncProcess<TDLibClient>.requestEnd)
    }

    // MARK: - Install

    // spectra-scenario: telegram-sync-process / Install / what install does
    func testInstallSaysWhatItDoesAndThenDoesIt() async throws {
        try await install()
        XCTAssertEqual(try program(), [executable, "sync", "run"])
        XCTAssertEqual(acts, ["bootstrap gui/501 \(file.path)"])
        let first = try XCTUnwrap(launchd.events.first)
        XCTAssertTrue(first.hasPrefix("says without a file"), first)
        let before = launchd.events.prefix { !$0.hasPrefix("bootstrap") }.joined(separator: "\n")
        for part in [file.path, executable, "sync run", "launchd", log.path] { XCTAssertTrue(before.contains(part), before) }
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o644)

        // Again, as after an update of the binary, while the old process takes 3 seconds to end.
        launchd.endsAfter = 3
        try await install("/opt/new/telegram-all")
        XCTAssertEqual(try program()?.first, "/opt/new/telegram-all")
        XCTAssertEqual(acts.suffix(3), ["bootout \(service)", "ended", "bootstrap gui/501 \(file.path)"])
        let said = try XCTUnwrap(launchd.events.last { $0.contains("unload") })
        XCTAssertLessThan(try XCTUnwrap(launchd.events.firstIndex(of: said)), try XCTUnwrap(launchd.events.firstIndex(of: "bootout \(service)")))
    }

    func testAnOldAgentThatDoesNotEndStopsTheInstall() async throws {
        let old = try write(executable: "/opt/old/telegram-all")
        launchd.isLoaded = true
        launchd.endsAfter = nil
        await assertFails(["did not end", "Operation now in progress"]) { try await self.install() }
        XCTAssertEqual(try Data(contentsOf: file), old)
        XCTAssertEqual(acts, ["bootout \(service)"])
    }

    func testAnAgentLaunchdRefusesIsRemovedAgain() async throws {
        launchd.refusal = "Bootstrap failed: 5: Input/output error"
        await assertFails(["Bootstrap failed: 5", "removed"]) { try await self.install() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    // spectra-scenario: telegram-sync-process / An install that fails / what is there afterwards
    func testAnInstallThatFailsPutsTheEarlierAgentBack() async throws {
        launchd.bootstrapCannotStart = true
        await assertFails(["removed again", "nothing is installed"]) { try await self.install() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))

        let old = try write(executable: "/opt/old/telegram-all")
        await assertFails(["put back", "not loaded"]) { try await self.install() }
        XCTAssertEqual(try Data(contentsOf: file), old)

        launchd.bootstrapCannotStart = false
        launchd.refusal = "Bootstrap failed: 5"
        for (refusals, isLoadedAgain) in [(1, true), (2, false)] {
            launchd.isLoaded = true
            launchd.refusals = refusals
            await assertFails(["Bootstrap failed: 5", isLoadedAgain ? "put back and loaded again" : "put back, but it is not loaded"]) {
                try await self.install()
            }
            XCTAssertEqual(try Data(contentsOf: file), old)
            XCTAssertEqual(launchd.isLoaded, isLoadedAgain)
            XCTAssertEqual(acts.suffix(3).filter { $0.hasPrefix("bootstrap") }.count, 2)
        }

        let foreign = Data("not a property list".utf8)
        launchd.isLoaded = true
        launchd.refusals = 1
        launchd.onRefusal = { [file] in try? foreign.write(to: file) }
        await assertFails(["changed meanwhile"]) { try await self.install() }
        XCTAssertEqual(try Data(contentsOf: file), foreign)
    }

    /// The directory cannot be written any more, but the earlier file is still whole.
    func testAnEarlierAgentThatIsStillThereIsLoadedWithoutWritingIt() async throws {
        let old = try write(executable: "/opt/old/telegram-all")
        launchd.isLoaded = true
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: agents.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: agents.path) }
        await assertFails(["put back and loaded again"]) { try await self.install() }
        XCTAssertEqual(try Data(contentsOf: file), old)
        XCTAssertTrue(launchd.isLoaded)
        XCTAssertEqual(acts, ["bootout \(service)", "bootstrap gui/501 \(file.path)"])
    }

    // spectra-scenario: telegram-sync-process / launchd gives no clear answer / a status that is neither 0 nor 113
    func testNothingIsChangedWhenLaunchdGivesNoClearAnswer() async throws {
        launchd.printStatus = 5
        await assertFails(["status 5", "Input/output error"]) { try await self.install() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let content = try write(executable: executable)
        await assertFails(["status 5"]) { try await self.makeAgent().uninstall() }
        XCTAssertEqual(try Data(contentsOf: file), content)
        XCTAssertEqual(acts, [])
        XCTAssertTrue(status(nil).contains("agent: unknown") && status(nil).contains("status 5"), status(nil))
    }

    // spectra-scenario: telegram-sync-process / Install refuses / when install refuses
    func testWhenInstallRefuses() async throws {
        let builds = directory.appendingPathComponent(".build/release")
        try FileManager.default.createDirectory(at: builds, withIntermediateDirectories: true)
        try Data().write(to: builds.appendingPathComponent("telegram-all"))
        let link = directory.appendingPathComponent("telegram-all")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: builds.appendingPathComponent("telegram-all"))
        for (path, reason) in [("/work/.build/release/telegram-all", "build directory"),
                               ("/work/DerivedData/x/telegram-all", "build directory"),
                               (link.path, "build directory"),
                               ("/private/tmp/telegram-all", "temporary files"),
                               ("/tmp/x/telegram-all", "temporary files"),
                               ("/var/tmp/telegram-all", "temporary files"),
                               ("/private/var/tmp/telegram-all", "temporary files"),
                               (directory.appendingPathComponent("telegram-all-2").path, "temporary files"),
                               ("bin/telegram-all", "not an absolute path")] {
            await assertFails([reason, path]) {
                try await self.install(path, login: { XCTFail("\(path): the login must not be looked at") })
            }
        }
        await assertFails(["no login here"]) { try await self.install(login: { throw NotLoggedIn() }) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: agents.path), "nothing is written")
        XCTAssertEqual(acts, [])
        // A name that only looks like one of them.
        try await install("/work/x.build/tmp/telegram-all")
    }

    func testAFileOfSomebodyElseIsNotTouched() async throws {
        let foreign = try PropertyListSerialization.data(
            fromPropertyList: ["Label": SyncAgent.label, "ProgramArguments": ["/bin/other"]], format: .xml, options: 0)
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        for content in [foreign, Data("not a property list".utf8)] {
            try content.write(to: file)
            launchd.isLoaded = true
            await assertFails([file.path, "did not write"]) { try await self.install() }
            await assertFails([file.path, "did not write"]) { try await self.makeAgent().uninstall() }
            XCTAssertEqual(try Data(contentsOf: file), content)
        }
        // A link to a file of ours is not the file install wrote.
        try FileManager.default.removeItem(at: file)
        let elsewhere = directory.appendingPathComponent("elsewhere.plist")
        try SyncAgent.propertyList(executable: executable, log: log.path).write(to: elsewhere)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: elsewhere)
        await assertFails([file.path, "did not write"]) { try await self.makeAgent().uninstall() }
        XCTAssertEqual(acts, [])
    }

    // spectra-scenario: telegram-sync-process / A property list that is not the agent's / one that was changed
    func testAChangedPropertyListIsForeign() throws {
        func change(_ body: (inout [String: Any]) -> Void, format: PropertyListSerialization.PropertyListFormat = .xml) throws {
            var list = try XCTUnwrap(PropertyListSerialization.propertyList(from: write(executable: executable), format: nil) as? [String: Any])
            body(&list)
            try PropertyListSerialization.data(fromPropertyList: list, format: format, options: 0).write(to: file)
        }
        try change({ _ in }, format: .binary)
        XCTAssertEqual(makeAgent().installed(), .ours(executable: executable), "the same list in another layout")
        for body: (inout [String: Any]) -> Void in [
            { $0["EnvironmentVariables"] = ["A": "b"] }, { $0["KeepAlive"] = false }, { $0["KeepAlive"] = nil },
            { $0["StandardErrorPath"] = "/elsewhere.log" }, { $0["ProgramArguments"] = [self.executable, "sync", "run", "--x"] },
            { $0["ProgramArguments"] = [String]() }, { $0["Label"] = "other" },
            { $0["ProgramArguments"] = ["bin/telegram-all", "sync", "run"] },
        ] {
            try change(body)
            XCTAssertEqual(makeAgent().installed(), .foreign, (try? String(contentsOf: file, encoding: .utf8)) ?? "")
        }
    }

    // spectra-scenario: telegram-sync-process / A property list that is not the agent's / one that appears while the agent ends
    func testAFileThatAppearsWhileTheAgentEndsStaysThere() async throws {
        let foreign = Data("not a property list".utf8)
        for command in [{ try await self.install() }, { try await self.makeAgent().uninstall() }] {
            _ = try write(executable: executable)
            launchd.isLoaded = true
            launchd.endsAfter = 2
            launchd.onEnd = { [file] in try? foreign.write(to: file) }
            await assertFails([file.path, "has been unloaded"], command)
            XCTAssertEqual(try Data(contentsOf: file), foreign)
        }
        XCTAssertFalse(acts.contains { $0.hasPrefix("bootstrap") })
    }

    func testAFileThatAppearsDuringTheLoginCheckLeavesTheAgentRunning() async throws {
        _ = try write(executable: executable)
        launchd.isLoaded = true
        let foreign = Data("not a property list".utf8)
        await assertFails([file.path, "left as they are"]) {
            try await self.install(login: { [file] in try foreign.write(to: file) })
        }
        XCTAssertEqual(try Data(contentsOf: file), foreign)
        XCTAssertTrue(launchd.isLoaded)
        XCTAssertEqual(acts, [])
    }

    // MARK: - Uninstall

    // spectra-scenario: telegram-sync-process / Uninstall / what uninstall does
    func testWhatUninstallDoes() async throws {
        _ = try write(executable: executable)
        let other = agents.appendingPathComponent("org.example.other.plist")
        try Data("other".utf8).write(to: other)
        launchd.isLoaded = true
        launchd.endsAfter = 2
        launchd.onEnd = { [file] in XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "removed only after the job has ended") }
        try await makeAgent().uninstall()
        XCTAssertEqual(acts, ["bootout \(service)", "ended"])
        XCTAssertTrue(launchd.events.prefix { $0.hasPrefix("says") }.contains { $0.contains("Removing \(file.path)") }, "said before it is done")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: agents.path), [other.lastPathComponent])

        launchd.isLoaded = true
        launchd.endsAfter = 0
        try await makeAgent().uninstall()
        XCTAssertFalse(launchd.isLoaded, "a job whose file is gone is unloaded too")

        let before = acts
        try await makeAgent().uninstall()
        XCTAssertEqual(acts, before)
        XCTAssertTrue(try XCTUnwrap(launchd.events.last).contains("not installed"))
    }

    func testAnAgentThatDoesNotEndKeepsItsFile() async throws {
        let content = try write(executable: executable)
        launchd.isLoaded = true
        launchd.endsAfter = nil
        await assertFails(["did not end"]) { try await self.makeAgent().uninstall() }
        XCTAssertEqual(try Data(contentsOf: file), content)
    }
}
