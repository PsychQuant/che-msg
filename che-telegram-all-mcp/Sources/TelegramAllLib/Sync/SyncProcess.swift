import Foundation
import os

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
                sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64(max(0, $0) * 1_000_000_000)) }) {
        self.date = date
        self.uptime = uptime
        self.sleep = sleep
    }
}

/// The resident sync process, `telegram-all sync run` (telegram-sync-process, PsychQuant/che-msg#62): the one
/// long-lived holder of TDLib. TDLib writes what arrives into its database on its own while it is open, so the
/// loop sends no requests; it keeps TDLib open and says in the state file how it is doing.
///
/// Opening, closing and the lock are `TDLibLifecycle`'s, without an idle close. While TDLib is logged in, a
/// `SyncRelay` takes requests of the MCP server, on tasks of its own.
public actor SyncProcess<Client: SyncClient> {
    /// Seconds between two heartbeats, and between two tries while another process holds TDLib.
    static var beat: TimeInterval { 10 }
    /// How long TDLib gets to leave the states in which it asks for its parameters or closes.
    static var settleTimeout: TimeInterval { 60 }
    /// How long TDLib stays closed while a login is needed, so that a session or a command can log in.
    static var loginRetry: TimeInterval { 300 }
    /// How long the requests that run may go on before they are cancelled and TDLib is closed.
    static var requestGrace: TimeInterval { 5 }
    /// How long a cancelled archive gets to end once TDLib has closed. With the 30 seconds a close may take, this
    /// and `requestGrace` stay below the 40 after which launchd kills a process it has asked to end.
    static var requestEnd: TimeInterval { 2 }

    private let lifecycle: TDLibLifecycle<Client>
    private let cacheDirectory: URL
    private let pid: Int32
    private let tdlib: (version: String, commit: String)
    private let syncState: TDLibSyncState
    private let readUserVersion: @Sendable () -> Int?
    private let clock: SyncClock
    private let log: @Sendable (String) -> Void
    private let archive: (@Sendable (Client, SyncRequest) async throws -> String)?
    private var relay: SyncRelay?
    private var userVersion: Int?
    private var userVersionIsRead = false
    private var hasStarted = false
    /// The last line of each kind, so that a state that lasts is said once and not at every heartbeat.
    private var said: [String: String] = [:]

    /// - Parameters:
    ///   - tdlib: the version and commit of the TDLib that writes the database.
    ///   - syncState: the one the client records its connection states in.
    ///   - userVersion: reads `user_version` of the database; called once each time TDLib is authorized.
    ///   - archive: does what another process asks for on the socket; without it there is no socket.
    ///   - open: creates the client and sets its parameters. It must not log in.
    public init(lock: sending TDLibProcessLock, pid: Int32 = getpid(),
                tdlib: (version: String, commit: String) = TDLibCacheDatabase.linkedTDLibVersion(),
                syncState: TDLibSyncState, userVersion: @escaping @Sendable () -> Int?, clock: SyncClock = SyncClock(),
                log: @escaping @Sendable (String) -> Void,
                archive: (@Sendable (Client, SyncRequest) async throws -> String)? = nil,
                open: @escaping @Sendable () async throws -> Client) {
        cacheDirectory = lock.cacheDirectory
        lifecycle = TDLibLifecycle(lock: lock, idleTimeout: nil, clock: clock.uptime, log: log, open: open)
        self.pid = pid
        self.tdlib = tdlib
        self.syncState = syncState
        readUserVersion = userVersion
        self.clock = clock
        self.log = log
        self.archive = archive
    }

    /// Archives and downloads that wait behind the one that runs.
    var waitingRequests: Int { relay?.waitingCount ?? 0 }

    /// Runs until the task is cancelled, then closes TDLib and returns true. Returns false as soon as TDLib cannot
    /// be given up: the lock is then held until the process is gone, so the process has to end. Only once for each
    /// `SyncProcess`: an actor does not keep two runs apart where they wait.
    public func run() async -> Bool {
        precondition(!hasStarted, "a SyncProcess runs once")
        hasStarted = true
        while !Task.isCancelled {
            guard await round() else { return false }
        }
        guard await release(.stopped, authorization: nil) else { return false }
        say("status", "stopped")
        return true
    }

    /// One step of the loop; false when TDLib had to be released and could not be.
    private func round() async -> Bool {
        let client: Client
        do {
            client = try await lifecycle.client { await self.write(.needsLogin, authorization: .waitingForParameters) }
        } catch TDLibLifecycle<Client>.AccessError.heldByAnotherProcess(let holder) {
            say("status", "TDLib is in use by \(holder.map { "process \($0)" } ?? "another process"); "
                + "trying again every \(Int(Self.beat)) s")
            await clock.sleep(Self.beat)
            return true
        } catch {
            say("status", "TDLib was not opened: \(error.localizedDescription); trying again every \(Int(Self.loginRetry)) s")
            await clock.sleep(Self.loginRetry)
            return true
        }
        let state = await settled(client)
        if Task.isCancelled { return true }
        guard state == .ready else {
            say("status", "TDLib is not logged in (\(state.rawValue)); it is released for a login (auth_run in a Claude "
                + "Code session, or telegram-all auth-phone) and opened again every \(Int(Self.loginRetry)) s")
            userVersion = nil
            userVersionIsRead = false
            write(.needsLogin, authorization: state)
            guard await release(.needsLogin, authorization: state) else { return false }
            await clock.sleep(Self.loginRetry)
            return true
        }
        if !userVersionIsRead {
            userVersion = readUserVersion()
            userVersionIsRead = true
        }
        say("status", "TDLib is open and logged in; keeping its database up to date")
        serve(client)
        write(.syncing, authorization: state)
        await clock.sleep(Self.beat)
        return true
    }

    /// The authorization state once TDLib has got past the states that end without anybody's help, or the one it
    /// has after `settleTimeout`. Any state but ready ends the taking of requests at once.
    private func settled(_ client: Client) async -> TDLibClient.AuthState {
        let start = clock.uptime()
        var nextBeat = start
        while true {
            let state: TDLibClient.AuthState = client.getAuthState()
            if state != .ready { relay?.stopAccepting() }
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

    // MARK: - Requests of other processes

    /// Listens on the socket, if it does not yet. Without the socket the process is as useful as before, so a
    /// failure is only said, and the next heartbeat tries again. It also tries again while a request still runs that
    /// was taken before TDLib stopped being authorized for a moment.
    private func serve(_ client: Client) {
        if relay?.hasEnded == true { relay = nil }
        guard relay == nil, let archive else { return }
        let relay = SyncRelay { try await archive(client, $0) }
        do {
            try relay.start(at: SyncSocket(cacheDirectory: cacheDirectory))
            self.relay = relay
            said["socket"] = nil
        } catch {
            say("socket", "requests of other sessions cannot be taken over: \(error.localizedDescription)")
        }
    }

    /// Takes no more requests, gives those that run `requestGrace` seconds, closes TDLib, writes `status` and only
    /// then releases the lock. Told to end before that, it writes `stopped`. Does nothing without the lock.
    ///
    /// Returns false when TDLib does not close, or an archive or a download goes on that could still write files. The
    /// lock is then kept, and only the end of the process frees it. A call that goes on is not waited for: all it does
    /// is ask TDLib, which is closed.
    private func release(_ status: SyncProcessState.Status, authorization: TDLibClient.AuthState?) async -> Bool {
        let relay = relay, clock = clock
        self.relay = nil
        if let relay {
            relay.stopAccepting()
            // A task of its own: this one can be cancelled, and then its sleeps return at once.
            await Task.detached { await Self.wait(Self.requestGrace, clock) { relay.isRunning } }.value
            relay.abandon()
        }
        // The step before the release runs in a task of the lifecycle, which is not the one that is cancelled.
        let isToldToEnd = OSAllocatedUnfairLock(initialState: false)
        await withTaskCancellationHandler {
            await lifecycle.shutdown {
                if let relay {
                    await Self.wait(Self.requestEnd, clock) { relay.isArchiving }
                    guard !relay.isArchiving else {
                        await self.say("request", "the archive of another session did not end")
                        return false
                    }
                }
                await self.writeLast(status, authorization: authorization, isToldToEnd: isToldToEnd)
                return true
            }
        } onCancel: {
            isToldToEnd.withLock { $0 = true }
        }
        guard await lifecycle.isOpen else { return true }
        write(.stopped, authorization: nil)
        // Never released: the lock's deinit would release it before the process has ended.
        _ = Unmanaged.passRetained(lifecycle)
        say("status", "TDLib could not be given up; this process ends with an error, which releases it")
        return false
    }

    /// Asks whether it is told to end only here, on the actor and right before it writes.
    private func writeLast(_ status: SyncProcessState.Status, authorization: TDLibClient.AuthState?,
                           isToldToEnd: OSAllocatedUnfairLock<Bool>) {
        let ends = isToldToEnd.withLock { $0 }
        write(ends ? .stopped : status, authorization: ends ? nil : authorization)
    }

    private static func wait(_ seconds: TimeInterval, _ clock: SyncClock, while goesOn: () -> Bool) async {
        let end = clock.uptime() + seconds
        while goesOn(), clock.uptime() < end { await clock.sleep(0.1) }
    }

    // MARK: - State file

    /// Only ever called while this process holds the lock, so the file always names the last process that did. Only
    /// `syncing` comes with a connection state: with the others TDLib is closed, or about to be.
    private func write(_ status: SyncProcessState.Status, authorization: TDLibClient.AuthState?) {
        let sync = syncState.snapshot
        let state = SyncProcessState(pid: pid, status: status, tdlibVersion: tdlib.version, tdlibCommit: tdlib.commit,
                                     userVersion: userVersion, authorizationState: authorization?.rawValue,
                                     connectionState: status == .syncing ? sync.connectionState : nil,
                                     unsyncedSeconds: sync.unsyncedSeconds, updatingSeconds: sync.updatingSeconds,
                                     heartbeatAt: Int64(clock.date().timeIntervalSince1970.rounded(.down)))
        do {
            try SyncStateFile(cacheDirectory: cacheDirectory).write(state)
            said["file"] = nil
        } catch {
            say("file", "the state file could not be written: \(error.localizedDescription)")
        }
    }

    private func say(_ kind: String, _ line: String) {
        guard said[kind] != line else { return }
        said[kind] = line
        log("telegram-all sync: " + line)
    }
}
