import Foundation
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "The archive lock ends with the call". A child
/// process has a copy of every descriptor of the server until its `exec`,
/// the archive lock's too, and the end of the call must drop the lock all
/// the same. `ChildKeepingDescriptor` keeps such a copy for as long as the
/// test runs, so no test here depends on hitting the moment before `exec`.
@Suite("archive lock and child processes")
struct ArchiveLockChildProcessTests {
    // spectra-scenario: slack-chat-archive / A child process is started while an archive runs / a child still has the lock's descriptor when the call returns
    @Test("the next call is not refused, although a child started during the first still has its descriptor",
          .timeLimit(.minutes(1)))
    func childStartedDuringCall() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = ArchiveConcurrencyTests.conversationDir(output)
        let (held, running) = try await ArchiveConcurrencyTests.heldCall(into: output)
        let child = try ChildKeepingDescriptor(of: conversation)
        defer { child.stop() }
        let lockedMeanwhile = ArchiveLockProbe.isLocked(conversation)

        held.release.open()
        let first = await running.value
        let (handler, _) = try await readHandler(ArchiveSafetyTests.slack())
        let second = await ArchiveToolTests.archive(handler, into: output)

        #expect(lockedMeanwhile, "the running call did not hold the lock")
        #expect(first.isError == false, "\(text(first))")
        #expect(second.isError == false, "\(text(second))")
        #expect(child.isRunning, "the child ended early, so it kept nothing")
    }

    // spectra-scenario: slack-chat-archive / A child process is started while an archive runs / the call ends with an error
    @Test("a call that failed under the lock holds none either", .timeLimit(.minutes(1)))
    func childStartedDuringFailingCall() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = ArchiveConcurrencyTests.conversationDir(output)
        try FileManager.default.createDirectory(at: conversation, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o500])
        let (held, running) = try await ArchiveConcurrencyTests.heldCall(into: output)
        let child = try ChildKeepingDescriptor(of: conversation)
        defer { child.stop() }

        held.release.open()
        let failed = await running.value

        expectError(failed, containing: ["Could not write"])
        #expect(!ArchiveLockProbe.isLocked(conversation), "the lock outlived the call")
        #expect(child.isRunning, "the child ended early, so it kept nothing")
    }
}

/// A child process with a copy of this process's descriptor of `file`: what
/// any child of the server has between its `fork` and its `exec`, kept until
/// `stop`. The child gets no other descriptor.
final class ChildKeepingDescriptor {
    private let pid: pid_t
    /// Once waited for, the pid is no longer this child's.
    private var ended = false

    init(of file: URL) throws {
        var wanted = stat()
        try #require(stat(file.path, &wanted) == 0, "no such file: \(file.path)")
        let copies = (0..<getdtablesize()).filter { descriptor in
            var found = stat()
            return fstat(descriptor, &found) == 0 && found.st_dev == wanted.st_dev && found.st_ino == wanted.st_ino
        }
        try #require(!copies.isEmpty, "no descriptor of this process has \(file.path) open")

        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        for descriptor in copies { posix_spawn_file_actions_addinherit_np(&actions, descriptor) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        // Longer than the tests' time limit; `stop` ends it.
        var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("300"), nil]
        defer { arguments.forEach { free($0) } }
        var child: pid_t = 0
        let code = posix_spawn(&child, "/bin/sleep", &actions, &attributes, &arguments, nil)
        try #require(code == 0, "could not start /bin/sleep: \(String(cString: strerror(code)))")
        pid = child
    }

    var isRunning: Bool {
        if !ended { ended = waitpid(pid, nil, WNOHANG) != 0 }
        return !ended
    }

    func stop() {
        guard isRunning else { return }
        kill(pid, SIGKILL)
        waitpid(pid, nil, 0)
        ended = true
    }
}
