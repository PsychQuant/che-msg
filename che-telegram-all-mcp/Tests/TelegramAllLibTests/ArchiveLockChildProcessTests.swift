import XCTest
@testable import TelegramAllLib

/// telegram-chat-archive, "The archive lock ends with the call" (PsychQuant/che-msg#159).
/// A child process has a copy of every descriptor of the server until its `exec`, the archive
/// lock's too, and the end of the call must drop the lock all the same. The child started here
/// keeps its copy until the test ends, so nothing depends on hitting the moment before `exec`.
final class ArchiveLockChildProcessTests: XCTestCase {
    /// Starts the child on the first page, while the archive holds its lock.
    private final class SpawningSource: ArchiveHistorySource, @unchecked Sendable {
        private let lockFile: URL
        private let failure: Error?
        private(set) var child: pid_t?

        init(lockFile: URL, failure: Error? = nil) {
            self.lockFile = lockFile
            self.failure = failure
        }

        func page(chatId: Int64, fromMessageId: Int64, limit: Int) async throws -> [[String: Any]] {
            if child == nil { child = try spawnKeepingDescriptor(of: lockFile) }
            if let failure { throw failure }
            return fromMessageId == 0 ? [ChatArchiverTests.msg(10, 5)] : []
        }
    }

    private struct SourceFailed: Error {}

    private func directory() -> (output: URL, lockFile: URL) {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("archive-lock-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: output) }
        return (output, output.appendingPathComponent("777/.archive.lock"))
    }

    private func archive(_ source: ArchiveHistorySource, into output: URL) async throws -> ChatArchiver.Result {
        try await ChatArchiver(source: source, sourceKind: .tdlib, isSynced: { true })
            .archive(.init(chatId: 777, outputDir: output, utcOffset: "+08:00"))
    }

    /// Fails when the child ended by itself: it would have kept no descriptor.
    private func stop(_ child: pid_t?, file: StaticString = #filePath, line: UInt = #line) {
        guard let child else { return XCTFail("no child was started", file: file, line: line) }
        guard waitpid(child, nil, WNOHANG) == 0 else { return XCTFail("the child ended early", file: file, line: line) }
        kill(child, SIGKILL)
        waitpid(child, nil, 0)
    }

    // spectra-scenario: telegram-chat-archive / A child process is started while an archive runs / a child still has the lock's descriptor when the call returns
    func testTheNextArchiveIsNotRefusedWhileAChildKeepsTheLockDescriptor() async throws {
        let (output, lockFile) = directory()
        let source = SpawningSource(lockFile: lockFile)
        defer { stop(source.child) }

        let first = try await archive(source, into: output)
        let second = try await archive(ChatArchiverTests.FakeSource([ChatArchiverTests.msg(20, 6)]), into: output)

        XCTAssertEqual(first.newMessages, 1)
        XCTAssertEqual(second.newMessages, 1)
    }

    // spectra-scenario: telegram-chat-archive / A child process is started while an archive runs / the call ends with an error
    func testAFailedArchiveKeepsNoLockWhileAChildKeepsItsDescriptor() async throws {
        let (output, lockFile) = directory()
        let source = SpawningSource(lockFile: lockFile, failure: SourceFailed())
        defer { stop(source.child) }

        do {
            _ = try await archive(source, into: output)
            XCTFail("the source's error must end the archive")
        } catch is SourceFailed {}
        let second = try await archive(ChatArchiverTests.FakeSource([ChatArchiverTests.msg(20, 6)]), into: output)

        XCTAssertEqual(second.newMessages, 1)
    }
}

/// Starts `/bin/sleep` with this process's descriptors of `file`, and no other.
private func spawnKeepingDescriptor(of file: URL) throws -> pid_t {
    var wanted = stat()
    guard stat(file.path, &wanted) == 0 else { throw POSIXError(.ENOENT) }
    let copies = (0..<getdtablesize()).filter { descriptor in
        var found = stat()
        return fstat(descriptor, &found) == 0 && found.st_dev == wanted.st_dev && found.st_ino == wanted.st_ino
    }
    guard !copies.isEmpty else { throw POSIXError(.EBADF) }   // the lock file is not open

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
    var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("300"), nil]
    defer { arguments.forEach { free($0) } }
    var child: pid_t = 0
    let code = posix_spawn(&child, "/bin/sleep", &actions, &attributes, &arguments, nil)
    guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
    return child
}
