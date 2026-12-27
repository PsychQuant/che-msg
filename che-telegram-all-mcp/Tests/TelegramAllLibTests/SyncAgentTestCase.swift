import XCTest
@testable import TelegramAllLib

/// What the tests of the launchd user agent share (PsychQuant/che-msg#62). `launchctl` is a fake, the directory is a
/// temporary one, and the sleeps take no time: nothing is loaded, unloaded or written where launchd looks.
class SyncAgentTestCase: XCTestCase {
    /// launchd as the agent sees it: one job, or none, and what happened, in order.
    final class FakeLaunchd: @unchecked Sendable {
        var isLoaded = false
        /// Seconds the job goes on after `bootout`; nil when it never ends.
        var endsAfter: TimeInterval? = 0
        var refusal: String?
        /// How many bootstraps are refused.
        var refusals = Int.max
        var bootstrapCannotStart = false
        /// Called when a bootstrap is refused.
        var onRefusal: () -> Void = {}
        /// What `print` answers instead of whether the job is there.
        var printStatus: Int32?
        /// Called when the job ends.
        var onEnd: () -> Void = {}
        private(set) var events: [String] = []
        private var endsIn: TimeInterval?

        func note(_ event: String) { events.append(event) }

        func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
            switch arguments.first {
            case "print":
                if let printStatus { return (printStatus, "Input/output error") }
                return isLoaded ? (0, "state = running") : (113, "Could not find service")
            case "bootout":
                note(arguments.joined(separator: " "))
                endsIn = endsAfter
                if endsAfter == 0 { isLoaded = false }
                return isLoaded ? (36, "Boot-out failed: 36: Operation now in progress") : (0, "")
            case "bootstrap":
                note(arguments.joined(separator: " "))
                if bootstrapCannotStart { throw POSIXError(.ENOENT) }
                if let refusal, refusals > 0 { refusals -= 1; onRefusal(); return (5, refusal) }
                isLoaded = true
                return (0, "")
            default:
                XCTFail("launchctl \(arguments)")
                return (64, "")
            }
        }

        func sleep(_ seconds: TimeInterval) {
            guard let left = endsIn else { return }
            endsIn = left - seconds
            if left - seconds <= 0, isLoaded { isLoaded = false; note("ended"); onEnd() }
        }
    }

    struct NotLoggedIn: LocalizedError { var errorDescription: String? { "no login here" } }

    let launchd = FakeLaunchd()
    var directory: URL!
    var agents: URL { directory.appendingPathComponent("LaunchAgents") }
    var log: URL { directory.appendingPathComponent("sync.log") }
    var file: URL { agents.appendingPathComponent(SyncAgent.label + ".plist") }
    let executable = "/opt/bin/telegram-all"
    var service: String { "gui/501/" + SyncAgent.label }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sync-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    func makeAgent() -> SyncAgent {
        SyncAgent(directory: agents, log: log, uid: 501, launchctl: { [launchd] in try launchd.run($0) },
                  sleep: { [launchd] in launchd.sleep($0) }, say: { [launchd, file] line in
                      launchd.note("says \(FileManager.default.fileExists(atPath: file.path) ? "with" : "without") a file: \(line)")
                  })
    }

    func install(_ path: String? = nil, login: @escaping () async throws -> Void = {}) async throws {
        try await makeAgent().install(executable: path ?? executable, checkLogin: login)
    }

    func write(executable: String) throws -> Data {
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        let data = try SyncAgent.propertyList(executable: executable, log: log.path)
        try data.write(to: file)
        return data
    }

    func program() throws -> [String]? {
        let list = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any]
        return list?["ProgramArguments"] as? [String]
    }

    func assertFails(_ words: [String], _ body: () async throws -> Void, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("expected a failure with \(words)", line: line)
        } catch {
            for word in words {
                XCTAssertTrue(error.localizedDescription.contains(word), error.localizedDescription, line: line)
            }
        }
    }

    var acts: [String] { launchd.events.filter { !$0.hasPrefix("says") } }

    func state(_ status: SyncProcessState.Status, age: Int64, connection: String? = nil) -> SyncProcessState {
        SyncProcessState(pid: 4242, status: status, tdlibVersion: "1.8.60", tdlibCommit: "cb863c16", userVersion: 14,
                         authorizationState: nil, connectionState: connection, unsyncedSeconds: 0, updatingSeconds: 0,
                         heartbeatAt: 1_800_000_000 - age)
    }

    func status(_ state: SyncProcessState?, holder: Int32? = nil) -> String {
        makeAgent().status(state: state, holder: holder, now: Date(timeIntervalSince1970: 1_800_000_000)).joined(separator: "\n")
    }
}
