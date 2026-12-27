import Foundation

/// TDLib as the sync process uses it.
public protocol SyncClient: TDLibClosable {
    func getAuthState() -> TDLibClient.AuthState
}

extension TDLibClient: SyncClient {}

/// The times the sync process works with; tests replace all three.
public struct SyncClock: Sendable {
    /// The time written as the heartbeat, which other processes compare with theirs.
    public let date: @Sendable () -> Date
    /// Monotonic seconds, which a change of the system time does not move.
    public let uptime: @Sendable () -> TimeInterval
    /// Returns early when the task is cancelled.
    public let sleep: @Sendable (TimeInterval) async -> Void

    public init(date: @escaping @Sendable () -> Date = { Date() },
                uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) {
        self.date = date
        self.uptime = uptime
        self.sleep = sleep
    }
}

/// The resident sync process, `telegram-all sync run` (telegram-sync-process, PsychQuant/che-msg#62): the one
/// long-lived holder of TDLib. TDLib writes what arrives into its database on its own while it is open, so the
/// loop sends no requests; it keeps TDLib open and says in the state file how it is doing.
///
/// Opening, closing and the lock are `TDLibLifecycle`'s, without an idle close. Only the task in `run` uses the
/// object, so it needs no lock of its own.
public final class SyncProcess<Client: SyncClient> {
    /// Seconds between two heartbeats, and between two tries while another process holds TDLib.
    static var beat: TimeInterval { 10 }
    /// How long TDLib gets to leave the states in which it asks for its parameters or closes.
    static var settleTimeout: TimeInterval { 60 }
    /// How long TDLib stays closed while a login is needed, so that a session or a command can log in.
    static var loginRetry: TimeInterval { 300 }

    private let lifecycle: TDLibLifecycle<Client>
    private let cacheDirectory: URL
    private let pid: Int32
    private let tdlib: (version: String, commit: String)
    private let syncState: TDLibSyncState
    private let readUserVersion: @Sendable () -> Int?
    private let clock: SyncClock
    private let log: @Sendable (String) -> Void
    private var userVersion: Int?
    private var userVersionIsRead = false
    /// The last line of each kind, so that a state that lasts is said once and not at every heartbeat.
    private var said: [String: String] = [:]

    /// - Parameters:
    ///   - tdlib: the version and commit of the TDLib that writes the database.
    ///   - syncState: the one the client records its connection states in.
    ///   - userVersion: reads `user_version` of the database; called once each time TDLib is authorized.
    ///   - open: creates the client and sets its parameters. It must not log in.
    public init(lock: TDLibProcessLock, pid: Int32 = getpid(),
                tdlib: (version: String, commit: String) = TDLibCacheDatabase.linkedTDLibVersion(),
                syncState: TDLibSyncState, userVersion: @escaping @Sendable () -> Int?, clock: SyncClock = SyncClock(),
                log: @escaping @Sendable (String) -> Void, open: @escaping @Sendable () async throws -> Client) {
        lifecycle = TDLibLifecycle(lock: lock, idleTimeout: nil, clock: clock.uptime, log: log, open: open)
        cacheDirectory = lock.cacheDirectory
        self.pid = pid
        self.tdlib = tdlib
        self.syncState = syncState
        readUserVersion = userVersion
        self.clock = clock
        self.log = log
    }

    /// Runs until the task is cancelled, then closes TDLib. Returns whether TDLib has closed; when it has not,
    /// the lock is held until the process is gone.
    public func run() async -> Bool {
        while !Task.isCancelled { await round() }
        await lifecycle.shutdown()
        let closed = await !lifecycle.isOpen
        write(.stopped, authorization: nil)
        say("status", closed ? "stopped" : "stopping although TDLib has not closed")
        return closed
    }

    private func round() async {
        let client: Client
        do {
            client = try await lifecycle.client()
        } catch TDLibLifecycle<Client>.AccessError.heldByAnotherProcess(let holder) {
            say("status", "TDLib is in use by \(holder.map { "process \($0)" } ?? "another process"); "
                + "trying again every \(Int(Self.beat)) s")
            write(.waiting, authorization: nil)
            await clock.sleep(Self.beat)
            return
        } catch {
            say("status", "TDLib was not opened: \(error.localizedDescription); trying again every \(Int(Self.loginRetry)) s")
            await waitForLogin(.waitingForParameters)
            return
        }
        let state = await settled(client)
        if Task.isCancelled { return }
        guard state == .ready else {
            say("status", "TDLib is not logged in (\(state.rawValue)); it is released for a login (auth_run in a Claude "
                + "Code session, or telegram-all auth-phone) and opened again every \(Int(Self.loginRetry)) s")
            await waitForLogin(state)
            return
        }
        if !userVersionIsRead {
            userVersion = readUserVersion()
            userVersionIsRead = true
        }
        say("status", "TDLib is open and logged in; keeping its database up to date")
        write(.syncing, authorization: state)
        await clock.sleep(Self.beat)
    }

    /// The authorization state once TDLib has got past the states that end without anybody's help, or the one it
    /// has after `settleTimeout`.
    private func settled(_ client: Client) async -> TDLibClient.AuthState {
        let start = clock.uptime()
        var nextBeat = start
        while true {
            let state: TDLibClient.AuthState = client.getAuthState()
            let now = clock.uptime()
            guard state == .waitingForParameters || state == .closing, now - start < Self.settleTimeout,
                  !Task.isCancelled else { return state }
            if now >= nextBeat {
                write(.syncing, authorization: state)
                nextBeat = now + Self.beat
            }
            await clock.sleep(0.1)
        }
    }

    /// Closes TDLib, releases the lock and waits `loginRetry` seconds, with heartbeats.
    private func waitForLogin(_ state: TDLibClient.AuthState) async {
        userVersion = nil
        userVersionIsRead = false
        write(.needsLogin, authorization: state)
        await lifecycle.shutdown()
        let end = clock.uptime() + Self.loginRetry
        while clock.uptime() < end, !Task.isCancelled {
            write(.needsLogin, authorization: state)
            await clock.sleep(min(Self.beat, end - clock.uptime()))
        }
    }

    // MARK: - State file

    private func write(_ status: SyncProcessState.Status, authorization: TDLibClient.AuthState?) {
        guard !anotherSyncProcessHoldsTDLib() else { return }
        let sync = syncState.snapshot
        let state = SyncProcessState(pid: pid, status: status, tdlibVersion: tdlib.version, tdlibCommit: tdlib.commit,
                                     userVersion: userVersion, authorizationState: authorization?.rawValue,
                                     connectionState: sync.connectionState, unsyncedSeconds: sync.unsyncedSeconds,
                                     updatingSeconds: sync.updatingSeconds,
                                     heartbeatAt: Int64(clock.date().timeIntervalSince1970.rounded(.down)))
        do {
            try SyncStateFile(cacheDirectory: cacheDirectory).write(state)
            said["file"] = nil
        } catch {
            say("file", "the state file could not be written: \(error.localizedDescription)")
        }
    }

    /// Whether the state file is that of another sync process that holds TDLib: every reader relies on it. The
    /// lock is asked only when the file names somebody else, which it does not while this process is the only one.
    private func anotherSyncProcessHoldsTDLib() -> Bool {
        guard let named = SyncStateFile(cacheDirectory: cacheDirectory).read()?.pid, named != pid else { return false }
        return SyncHolder(cacheDirectory: cacheDirectory).current()?.pid == named
    }

    private func say(_ kind: String, _ line: String) {
        guard said[kind] != line else { return }
        said[kind] = line
        log("telegram-all sync: " + line)
    }
}
