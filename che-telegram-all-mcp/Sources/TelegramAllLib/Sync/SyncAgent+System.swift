import Foundation

// The parts that touch this Mac. No test runs them.

extension SyncAgent {
    /// The agent of the user who runs this process.
    public static func ofThisUser(say: @escaping (String) -> Void) -> SyncAgent {
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return SyncAgent(directory: library.appendingPathComponent("LaunchAgents"),
                         log: library.appendingPathComponent("Logs/che-telegram-all-mcp.sync.log"), uid: getuid(),
                         launchctl: runLaunchctl, sleep: { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
                         say: say)
    }

    /// The absolute path this process was started from, before symbolic links are followed: a link that a package
    /// manager moves to the next version stays right.
    public static var executableOfThisProcess: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }

    /// What `status` needs to know besides the agent itself.
    public func currentStatus() -> [String] {
        let lock = TDLibProcessLock()
        return status(state: SyncStateFile(cacheDirectory: lock.cacheDirectory).read(), holder: lock.holder())
    }

    private static func runLaunchctl(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

extension SyncLogin {
    /// The check for this account: the real lock, Keychain and TDLib. It sends no phone number, code or password.
    public static func checkThisAccount() async throws {
        try await check(lock: TDLibProcessLock(), keychain: SecurityCLICredentialSource(),
                        sleep: { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
                        open: { try await TDLibClient(credentials: NoKeychainCredentialSource(), autoFire: false) },
                        setParameters: { try await $0.setParameters(apiId: $1.apiId, apiHash: $1.apiHash) })
    }
}
