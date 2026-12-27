import Foundation

/// A TDLib instance that can be asked to close. `SendableMetatype`: no conformance is bound to an actor, so
/// generic code outside `TDLibLifecycle` can hand its client type to it.
public protocol TDLibClosable: AnyObject, SendableMetatype {
    /// Asks TDLib to close and waits for `authorizationStateClosed`; returns
    /// false if TDLib has not reported it within `timeout` seconds.
    func close(timeout: TimeInterval) async -> Bool
}

/// Opens TDLib on first use and closes it after an idle period
/// (PsychQuant/che-msg#58).
///
/// The first caller to need TDLib takes the `TDLibProcessLock` and opens a
/// client; later callers share it. When no call has used TDLib for the idle
/// timeout, `checkIdle` closes it and releases the lock, but only after TDLib
/// reports `authorizationStateClosed`; a close that does not finish within 30
/// seconds keeps the lock and is retried at the next idle check.
public actor TDLibLifecycle<Client: TDLibClosable> {
    public enum AccessError: Error, Equatable {
        /// Another process holds TDLib; `pid` is nil when it is not recorded.
        case heldByAnotherProcess(pid: Int32?)
    }

    /// How long a close may take before the lock is kept and the close retried.
    public static var closeTimeout: TimeInterval { 30 }

    private enum State {
        case closed
        case opening(Task<Client, Error>)
        case open(Client)
        case closing(Task<Bool, Never>, Client)
    }

    private let lock: TDLibProcessLock
    private let idleTimeout: TimeInterval?
    private let clock: @Sendable () -> TimeInterval
    private let log: @Sendable (String) -> Void
    private let open: @Sendable () async throws -> Client
    private var state: State = .closed
    private var lastUse: TimeInterval = 0
    private var closePending = false
    private var callsInProgress = 0

    /// - Parameters:
    ///   - idleTimeout: seconds without a call before TDLib is closed; nil never closes.
    ///   - clock: monotonic seconds.
    ///   - log: receives the line written when a close does not finish.
    ///   - open: creates the TDLib client.
    public init(lock: TDLibProcessLock, idleTimeout: TimeInterval?,
                clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                log: @escaping @Sendable (String) -> Void = { fputs($0 + "\n", stderr) },
                open: @escaping @Sendable () async throws -> Client) {
        self.lock = lock
        self.idleTimeout = idleTimeout
        self.clock = clock
        self.log = log
        self.open = open
    }

    /// Whether a TDLib client exists in this process.
    public var isOpen: Bool {
        switch state {
        case .open, .closing: return true
        case .closed, .opening: return false
        }
    }

    /// The TDLib client, opened if needed. Throws `heldByAnotherProcess`
    /// without opening anything when another process holds TDLib. When TDLib
    /// cannot be opened, `whenOpenFails` runs before the lock is released.
    public func client(whenOpenFails: @Sendable () -> Void = {}) async throws -> Client {
        while true {
            switch state {
            case .open(let client):
                lastUse = clock()
                return client
            case .opening(let task):
                let client = try await task.value
                lastUse = clock()
                return client
            case .closing(let task, let client):
                settleClose(await task.value, client: client)
            case .closed:
                if case .heldBy(let pid) = lock.acquire() { throw AccessError.heldByAnotherProcess(pid: pid) }
                let task = Task { try await open() }
                state = .opening(task)
                do {
                    let client = try await task.value
                    state = .open(client)
                    lastUse = clock()
                    return client
                } catch {
                    whenOpenFails()
                    state = .closed
                    lock.release()
                    throw error
                }
            }
        }
    }

    /// The TDLib client for a tool call, opened if needed. The call counts as
    /// in progress until `endCall`; the idle close never closes TDLib while a
    /// call is in progress. Throws like `client()`.
    public func beginCall() async throws -> Client {
        let client = try await client()
        callsInProgress += 1
        return client
    }

    /// Ends a call begun with `beginCall`; idle time counts from now.
    public func endCall() {
        callsInProgress = max(0, callsInProgress - 1)
        lastUse = clock()
    }

    /// Closes TDLib and releases the lock when it has been idle for the
    /// timeout, or retries a close that did not finish last time.
    public func checkIdle() async {
        guard let idleTimeout, case .open(let client) = state, callsInProgress == 0,
              closePending || clock() - lastUse >= idleTimeout else { return }
        let task = Task { await close(client) }
        state = .closing(task, client)
        settleClose(await task.value, client: client)
    }

    /// Closes TDLib, if this process has it open or is opening it, and
    /// releases the lock. The server awaits this before it exits, so TDLib
    /// never shuts down concurrently with the process's own teardown (a close
    /// racing process exit crashed TDLib in `Td::clear`). A close that does
    /// not finish is not retried; the kernel drops the flock at exit.
    ///
    /// `beforeRelease` runs when TDLib has closed and the lock is still held;
    /// when it returns false, the lock stays held as after such a close.
    public func shutdown(beforeRelease: @escaping @Sendable () async -> Bool = { true }) async {
        while true {
            switch state {
            case .closed:
                return
            case .opening(let task):
                _ = try? await task.value
                await Task.yield()   // let the opener record the result
            case .closing(let task, let client):
                settleClose(await task.value, client: client)
                if case .open = state { return }
            case .open(let client):
                let task = Task {
                    guard await close(client) else { return false }
                    return await beforeRelease()
                }
                state = .closing(task, client)
                settleClose(await task.value, client: client)
                return
            }
        }
    }

    /// Forgets a client that has closed itself — after `logout` (#63) — and
    /// releases the lock, so the next call opens a new client. Does nothing
    /// unless a client is open.
    public func discardClosedClient() {
        guard case .open = state else { return }
        state = .closed
        closePending = false
        lock.release()
    }

    /// Closes `client` and says so when it does not finish.
    private func close(_ client: Client) async -> Bool {
        if await client.close(timeout: Self.closeTimeout) { return true }
        log("che-telegram-all-mcp: TDLib did not report authorizationStateClosed within "
            + "\(Int(Self.closeTimeout)) s; keeping the TDLib lock and retrying at the next idle check")
        return false
    }

    /// Applies a finished close; whichever of `checkIdle` and `client` sees it
    /// first does so, the other finds the state already settled.
    private func settleClose(_ closed: Bool, client: Client) {
        guard case .closing(_, let closing) = state, closing === client else { return }
        if closed {
            state = .closed
            closePending = false
            lock.release()
        } else {
            state = .open(client)
            closePending = true
        }
    }
}

/// `CHE_TELEGRAM_ALL_IDLE_TIMEOUT`: whole seconds before an idle TDLib closes.
public enum IdleTimeout {
    public static let environmentVariable = "CHE_TELEGRAM_ALL_IDLE_TIMEOUT"
    public static let defaultSeconds: TimeInterval = 600

    /// The idle timeout for `value`, or nil when idle closing is disabled
    /// (`0`). Unset or empty means the default; any other value that is not a
    /// whole number of seconds at least 0 means the default plus one warning.
    public static func parse(_ value: String?, warn: (String) -> Void) -> TimeInterval? {
        guard let raw = value?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return defaultSeconds }
        guard let seconds = Int(raw), seconds >= 0 else {
            warn("che-telegram-all-mcp: ignoring \(environmentVariable)=\(raw) (expected whole seconds, 0 or more); "
                 + "using \(Int(defaultSeconds))")
            return defaultSeconds
        }
        return seconds == 0 ? nil : TimeInterval(seconds)
    }

    /// `parse` applied to the process environment, warnings to stderr.
    public static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> TimeInterval? {
        parse(environment[environmentVariable], warn: { fputs($0 + "\n", stderr) })
    }
}
