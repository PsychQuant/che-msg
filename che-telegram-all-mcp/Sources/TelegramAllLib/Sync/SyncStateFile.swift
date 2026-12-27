import Foundation

/// How the resident sync process (`telegram-all sync run`) is doing, as its state file says it
/// (telegram-sync-process, PsychQuant/che-msg#62). It holds no credential, name or message.
public struct SyncProcessState: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        /// It holds TDLib and keeps the database up to date.
        case syncing
        /// TDLib is not logged in, or could not be opened; it releases TDLib and tries again later.
        case needsLogin = "needs_login"
        case stopped
    }

    /// A heartbeat older than this means that the process does not seem to run. It writes one every 10 seconds.
    public static let staleAfterSeconds = 60

    public let pid: Int32
    public let status: Status
    /// The TDLib linked into the sync process, which writes the database.
    public let tdlibVersion: String
    public let tdlibCommit: String
    /// `PRAGMA user_version` of `db.sqlite`; nil until TDLib is authorized, or when it cannot be read.
    public let userVersion: Int?
    /// A `TDLibClient.AuthState` raw value; nil while the process has not opened TDLib.
    public let authorizationState: String?
    /// As in `TDLibSyncState.Snapshot`.
    public let connectionState: String?
    public let unsyncedSeconds: Int
    public let updatingSeconds: Int
    /// When this was written, in Unix seconds: another process compares it with its own time.
    public let heartbeatAt: Int64

    public init(pid: Int32, status: Status, tdlibVersion: String, tdlibCommit: String, userVersion: Int?,
                authorizationState: String?, connectionState: String?, unsyncedSeconds: Int, updatingSeconds: Int,
                heartbeatAt: Int64) {
        self.pid = pid
        self.status = status
        self.tdlibVersion = tdlibVersion
        self.tdlibCommit = tdlibCommit
        self.userVersion = userVersion
        self.authorizationState = authorizationState
        self.connectionState = connectionState
        self.unsyncedSeconds = unsyncedSeconds
        self.updatingSeconds = updatingSeconds
        self.heartbeatAt = heartbeatAt
    }

    private enum CodingKeys: String, CodingKey {
        case pid, status
        case tdlibVersion = "tdlib_version"
        case tdlibCommit = "tdlib_commit"
        case userVersion = "user_version"
        case authorizationState = "authorization_state"
        case connectionState = "connection_state"
        case unsyncedSeconds = "unsynced_seconds"
        case updatingSeconds = "updating_seconds"
        case heartbeatAt = "heartbeat_at"
    }

    /// Every field is always there: one without a value is null, which the synthesized version would leave out.
    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(pid, forKey: .pid)
        try fields.encode(status, forKey: .status)
        try fields.encode(tdlibVersion, forKey: .tdlibVersion)
        try fields.encode(tdlibCommit, forKey: .tdlibCommit)
        try fields.encode(userVersion, forKey: .userVersion)
        try fields.encode(authorizationState, forKey: .authorizationState)
        try fields.encode(connectionState, forKey: .connectionState)
        try fields.encode(unsyncedSeconds, forKey: .unsyncedSeconds)
        try fields.encode(updatingSeconds, forKey: .updatingSeconds)
        try fields.encode(heartbeatAt, forKey: .heartbeatAt)
    }

    /// Whole seconds since the heartbeat; 0 for one dated a little later than `now`. No process writes one that is
    /// further ahead than `staleAfterSeconds` or too far back to count, so such a value is as old as can be.
    public func heartbeatAge(now: Date) -> Int {
        let age = now.timeIntervalSince1970.rounded(.down) - Double(heartbeatAt)
        guard age >= -Double(Self.staleAfterSeconds) else { return .max }
        return Int(exactly: max(0, age)) ?? .max
    }

    public func seemsToRun(now: Date) -> Bool {
        heartbeatAge(now: now) <= Self.staleAfterSeconds
    }
}

/// The state file: one JSON object next to the TDLib lock's owner file, readable only by the user. Only the process
/// that holds the lock writes it, so nobody replaces the record of the one that does.
public struct SyncStateFile: Sendable {
    public let url: URL

    public init(cacheDirectory: URL) {
        url = cacheDirectory.appendingPathComponent("che-telegram-all-mcp.tdlib.sync.json")
    }

    /// Replaces the file in one step, so that a reader sees the old content or the new one, never a part.
    public func write(_ state: SyncProcessState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(state)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Self.lastError() }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
            guard rename(temporary.path, url.path) == 0 else { throw Self.lastError() }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }

    /// The state, or nil when there is no file or it does not hold one.
    public func read() -> SyncProcessState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SyncProcessState.self, from: data)
    }

    private static func lastError() -> Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

/// Answers whether the process that holds TDLib is the sync process. The state file alone cannot tell: it
/// stays after a crash. So it counts only while the TDLib lock is held by the process it names.
public struct SyncHolder: Sendable {
    /// How the sync process releases TDLib, for messages that name it as the holder. It never does so on its own.
    public static let releaseHint = "It keeps TDLib until it is ended. If the user wants to use this now, they can end it "
        + "(telegram-all sync uninstall when it was installed with telegram-all sync install; Control-C or SIGTERM to its "
        + "PID when telegram-all sync run was started by hand), try again, and start it again the same way afterwards."

    private let cacheDirectory: URL

    public init(cacheDirectory: URL) {
        self.cacheDirectory = cacheDirectory
    }

    /// The state of the sync process when it holds TDLib right now, otherwise nil.
    public func current() -> SyncProcessState? {
        state(ofHolder: TDLibProcessLock(cacheDirectory: cacheDirectory).holder())
    }

    /// The state of the sync process when it is `pid`, the holder of the TDLib lock, otherwise nil.
    public func state(ofHolder pid: Int32?) -> SyncProcessState? {
        guard let pid, let state = SyncStateFile(cacheDirectory: cacheDirectory).read(), state.pid == pid else { return nil }
        return state
    }
}
