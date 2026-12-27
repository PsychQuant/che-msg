import Foundation
import Testing
@testable import SlackWebLib

/// `SlackIndexLock`, on lock files in a new temporary folder per test. The
/// lock of a real `slack-all` is never opened.
@Suite("The lock on the stored workspaces")
final class SlackIndexLockTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("slack-index-lock-\(UUID().uuidString)")
    var file: URL { folder.appendingPathComponent("che-slack-mcp/workspaces.lock") }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func lock(timeout: TimeInterval = 10) -> SlackIndexLock { SlackIndexLock(file: file, timeout: timeout) }

    func permissions(_ url: URL) throws -> Int? {
        (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
    }

    /// Runs a holder that keeps the lock until `body` returns.
    func whileHeld(_ body: () async throws -> Void) async throws {
        let (started, start) = AsyncStream.makeStream(of: Void.self)
        let (released, release) = AsyncStream.makeStream(of: Void.self)
        let lock = lock()
        let holder = Task {
            try await lock.holding {
                start.finish()
                for await _ in released {}
            }
        }
        for await _ in started {}
        defer { release.finish() }
        try await body()
        release.finish()
        try await holder.value
    }

    @Test("the body runs and its value is returned; the folder is 0700 and the file 0600, and the file stays")
    func createsPrivateFile() async throws {
        let value = try await lock().holding { 7 }

        #expect(value == 7)
        #expect(try permissions(file.deletingLastPathComponent()) == 0o700)
        #expect(try permissions(file) == 0o600)
    }

    @Test("the lock is free again after the body returns or throws")
    func releases() async throws {
        struct Failure: Error {}
        let lock = lock(timeout: 0)

        await #expect(throws: Failure.self) { try await lock.holding { throw Failure() } }
        try await lock.holding {}
        try await lock.holding {}
    }

    /// A child process has a copy of every descriptor until its `exec`. A
    /// copy made in this process keeps the lock the same way, and stays for
    /// as long as the test runs, so nothing depends on hitting that moment.
    @Test("the lock is free after the body returns or throws, although a copy of its descriptor is still open",
          arguments: [false, true])
    func releasesWithCopyOpen(bodyThrows: Bool) async throws {
        struct Failure: Error {}
        let lock = lock(timeout: 0)
        var copy: Int32 = -1
        defer { close(copy) }

        do {
            try await lock.holding {
                copy = try copyOfDescriptor()
                if bodyThrows { throw Failure() }
            }
        } catch is Failure {}

        #expect(fcntl(copy, F_GETFD) != -1, "the copy is not open, so it kept nothing")
        try await lock.holding {}
    }

    /// A copy of the descriptor this process has `file` open with.
    func copyOfDescriptor() throws -> Int32 {
        var wanted = stat()
        try #require(stat(file.path, &wanted) == 0)
        let held = try #require((0..<getdtablesize()).first { descriptor in
            var found = stat()
            return fstat(descriptor, &found) == 0 && found.st_dev == wanted.st_dev && found.st_ino == wanted.st_ino
        }, "no descriptor of this process has the lock file open")
        let copy = fcntl(held, F_DUPFD_CLOEXEC, 0)
        try #require(copy >= 0)
        return copy
    }

    @Test("a second holder waits until the first is done")
    func waits() async throws {
        let order = Order()
        let lock = lock()
        try await lock.holding {
            order.append("first in")
            order.waiter = Task {
                try await lock.holding { order.append("second in") }
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            order.append("first out")
        }
        try await order.waiter?.value

        #expect(order.events == ["first in", "first out", "second in"])
    }

    @Test("a holder that takes longer than the wait: busy, and the body does not run")
    func busy() async throws {
        let second = lock(timeout: 0.2)
        try await whileHeld {
            let error = await #expect(throws: SlackIndexLockError.self) {
                try await second.holding { Issue.record("the body ran while another holder had the lock") }
            }
            #expect(error == .busy(after: 0.2))
            #expect(error?.description.contains("Another slack-all") == true)
            #expect(error?.description.contains("Nothing was changed") == true)
        }
        try await second.holding {}
    }

    @Test("a cancelled wait ends with CancellationError, and the body does not run")
    func cancelledWait() async throws {
        let second = lock()
        try await whileHeld {
            let waiter = Task {
                try await second.holding { Issue.record("the body ran while another holder had the lock") }
            }
            try await Task.sleep(nanoseconds: 100_000_000)
            waiter.cancel()
            await #expect(throws: CancellationError.self) { try await waiter.value }
        }
    }

    /// Another process, not only another task: `lockf` takes the same kind
    /// of lock (`flock`), and exits 75 at once when it is taken (`-t 0`).
    @Test("another process finds the lock taken while it is held, and free afterwards",
          .enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/lockf")))
    func otherProcess() async throws {
        let file = self.file
        @Sendable func lockfStatus() throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/lockf")
            process.arguments = ["-k", "-s", "-t", "0", file.path, "/usr/bin/true"]
            process.standardInput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }

        let whileHeld = try await lock().holding { try lockfStatus() }
        let afterwards = try lockfStatus()

        #expect(whileHeld == 75)
        #expect(afterwards == 0)
    }

    @Test("a lock file that is a link, or a folder that cannot be made, is an error naming it, and the body does not run")
    func unusable() async throws {
        let parent = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try Data().write(to: folder.appendingPathComponent("elsewhere"))
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: folder.appendingPathComponent("elsewhere"))
        let underFile = SlackIndexLock(file: folder.appendingPathComponent("elsewhere/below/workspaces.lock"), timeout: 0)

        for lock in [lock(timeout: 0), underFile] {
            let error = await #expect(throws: SlackIndexLockError.self) {
                try await lock.holding { Issue.record("the body ran without the lock") }
            }
            guard case .unusable(let path, _)? = error else {
                Issue.record("expected unusable, got \(String(describing: error))")
                continue
            }
            #expect(path == lock.file.path)
            #expect(error?.description.contains(path) == true)
            #expect(error?.description.contains("Nothing was changed") == true)
        }
    }

    @Test("slack-all's lock is a file of its own in Application Support, waited for at most 30 seconds")
    func standard() {
        let lock = SlackIndexLock.standard(home: URL(fileURLWithPath: "/Users/someone"))

        #expect(lock.file.path == "/Users/someone/Library/Application Support/che-slack-mcp/workspaces.lock")
        #expect(lock.timeout == 30)
    }
}

/// What happened, in order.
private final class Order: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    private var task: Task<Void, any Error>?

    var events: [String] { lock.withLock { log } }
    var waiter: Task<Void, any Error>? {
        get { lock.withLock { task } }
        set { lock.withLock { task = newValue } }
    }

    func append(_ event: String) { lock.withLock { log.append(event) } }
}
