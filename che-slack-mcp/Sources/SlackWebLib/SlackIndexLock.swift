import Foundation

/// Why the lock on the stored workspaces was not taken. In every case the
/// work it protects did not start.
public enum SlackIndexLockError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    /// Another holder still had it after `after` seconds.
    case busy(after: TimeInterval)
    /// The lock file at `path` could not be made, opened or locked.
    case unusable(path: String, reason: String)

    public var description: String {
        switch self {
        case .busy(let seconds):
            return "Another slack-all is changing the stored workspaces and did not finish within \(formatSeconds(seconds)) s. "
                + "Nothing was changed; run the command again when the other one has ended."
        case .unusable(let path, let reason):
            return "Could not lock \(path), which keeps two slack-all commands from changing the stored workspaces at once: "
                + "\(reason). Nothing was changed."
        }
    }

    public var errorDescription: String? { description }
}

/// Lets one `slack-all` at a time change the stored workspaces (spec:
/// slack-credentials, "One slack-all changes the stored workspaces at a
/// time"). `SLACK_WORKSPACES` is one item listing every workspace, so a
/// change reads it, changes the list and writes all of it back; two at once
/// would drop each other's change, and two on one workspace could mix their
/// writes and deletes of its token and cookie.
///
/// The lock is an exclusive `flock` on a file of its own, opened anew by
/// each holder. A `flock` belongs to the open file description, so it holds
/// between processes and between tasks of one process, and the kernel drops
/// it when the process ends, however it ends (when it is killed, once a child
/// that was just started has reached its `exec`). The file is empty and is left
/// in place: a file removed on release could be locked by one waiter and
/// made anew by the next. Child processes do not inherit it (`O_CLOEXEC`),
/// but have a copy of the descriptor until their `exec`. Closing alone drops
/// the lock only with the last copy, so releasing is an explicit `LOCK_UN`,
/// then `close` (#198).
///
/// Only commands that take this lock are kept apart; a program that writes
/// the items with `security` itself is not stopped.
public struct SlackIndexLock: Sendable {
    public let file: URL
    /// How long `holding` waits for another holder, in seconds.
    public let timeout: TimeInterval

    /// There is no default file, so a caller, a test above all, never locks
    /// the user's real one without naming it.
    public init(file: URL, timeout: TimeInterval = 30) {
        self.file = file
        self.timeout = timeout
    }

    /// The lock every `slack-all` of the user whose home is `home` shares.
    public static func standard(home: URL) -> SlackIndexLock {
        SlackIndexLock(file: home.appendingPathComponent("Library/Application Support/che-slack-mcp/workspaces.lock"))
    }

    static let retryInterval: TimeInterval = 0.05

    /// Runs `body` while holding the lock, and releases it on every way out
    /// of `body`. Not reentrant: a `body` that takes the same lock waits for
    /// itself.
    ///
    /// - Throws: `SlackIndexLockError` or `CancellationError` when the lock
    ///   was not taken, with `body` not run; otherwise what `body` throws.
    public func holding<T>(_ body: () async throws -> T) async throws -> T {
        let descriptor = try openFile()
        defer { unlockAndClose(descriptor) }
        try await acquire(descriptor)
        return try await body()
    }

    /// Opens the lock file, making it (0600) and its folder (0700) when they
    /// are missing. A link in the file's place is refused.
    private func openFile() throws -> Int32 {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw SlackIndexLockError.unusable(path: file.path, reason: "its folder could not be created")
        }
        let descriptor = open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw unusable(errno) }
        return descriptor
    }

    /// Tries the lock until it is free or `timeout` has passed. It never
    /// blocks the thread, and a cancelled task stops waiting.
    private func acquire(_ descriptor: Int32) async throws {
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(max(0, timeout) * 1_000_000_000)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard code == EWOULDBLOCK || code == EINTR else { throw unusable(code) }
            guard DispatchTime.now().uptimeNanoseconds < deadline else { throw SlackIndexLockError.busy(after: timeout) }
            try await Task.sleep(nanoseconds: UInt64(Self.retryInterval * 1_000_000_000))
        }
    }

    /// `LOCK_UN` drops the lock whatever other copies of `descriptor` exist;
    /// it does nothing when `acquire` did not get the lock.
    private func unlockAndClose(_ descriptor: Int32) {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }

    private func unusable(_ code: Int32) -> SlackIndexLockError {
        .unusable(path: file.path, reason: String(cString: strerror(code)))
    }
}
