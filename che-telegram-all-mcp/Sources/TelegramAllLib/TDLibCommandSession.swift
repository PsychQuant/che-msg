import Foundation

/// TDLib for one `telegram-all` command (PsychQuant/che-msg#61).
///
/// The CLI takes the same `TDLibProcessLock` as the server before it opens
/// TDLib, so a CLI command and a session never run on one database (and one
/// auth key) at once. While another process holds TDLib the command opens
/// nothing and names the holder.
public enum TDLibCommandSession {
    /// Thrown by `run` when another process holds TDLib; nothing was opened.
    public struct Held: Error, Equatable {
        /// `heldMessage` for the holder.
        public let message: String
    }

    /// Thrown by `run` after the command succeeded when TDLib did not close;
    /// the lock is kept until the process exits.
    public struct NotClosed: Error, Equatable {}

    /// The line `telegram-all` prints when another process holds TDLib. `isSyncProcess` when that process is the
    /// resident sync process, which does not release TDLib on its own (#62).
    public static func heldMessage(holderPid: Int32?, isSyncProcess: Bool = false) -> String {
        let holder: String
        switch holderPid {
        case let pid? where isSyncProcess: holder = "the sync process (PID \(pid))"
        case let pid?: holder = "process \(pid)"
        case nil: holder = "another process (unknown holder)"
        }
        return "telegram-all: TDLib is in use by \(holder), so this command did not open it. "
            + (isSyncProcess ? SyncHolder.releaseHint : TDLibProcessLock.holderReleaseHint)
    }

    /// Takes `lock`: nil when this process now holds it, otherwise the
    /// message naming the process that does.
    public static func acquire(_ lock: TDLibProcessLock) -> String? {
        guard case .heldBy(let pid) = lock.acquire() else { return nil }
        let isSyncProcess = SyncHolder(cacheDirectory: lock.cacheDirectory).state(ofHolder: pid) != nil
        return heldMessage(holderPid: pid, isSyncProcess: isSyncProcess)
    }

    /// Takes `lock`, opens TDLib with `open`, and runs `body` with it. Then
    /// closes TDLib and only after that releases the lock, whether `body`
    /// returned or threw; the lock is not left to `deinit` order, since Swift
    /// can release a local before the end of its scope. A close that does not
    /// finish within 30 s keeps the lock until the process exits (the kernel
    /// drops the flock then), so no other process opens TDLib while this one
    /// may still be running it, and fails the command: `body`'s error if it
    /// threw, otherwise `NotClosed`. Throws `Held` without opening anything
    /// when another process holds TDLib.
    public static func run<Client: TDLibClosable, T>(
        lock: TDLibProcessLock,
        log: (String) -> Void = { fputs($0 + "\n", stderr) },
        open: () async throws -> Client,
        body: (Client) async throws -> T
    ) async throws -> T {
        if let message = acquire(lock) { throw Held(message: message) }
        let client: Client
        do {
            client = try await open()
        } catch {
            lock.release()
            throw error
        }
        let result: Result<T, Error>
        do {
            result = .success(try await body(client))
        } catch {
            result = .failure(error)
        }
        let timeout = TDLibLifecycle<Client>.closeTimeout
        if await client.close(timeout: timeout) {
            lock.release()
        } else {
            log("telegram-all: TDLib did not report authorizationStateClosed within \(Int(timeout)) s; "
                + "keeping the TDLib lock until telegram-all exits")
            // Never released: the lock's deinit would release it otherwise.
            _ = Unmanaged.passRetained(lock)
            if case .success = result { throw NotClosed() }
        }
        return try result.get()
    }
}
