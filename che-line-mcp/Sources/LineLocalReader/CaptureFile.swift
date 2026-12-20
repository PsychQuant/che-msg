import Darwin
import Foundation

/// Only an explicit download command creates a destination. A query never
/// creates a folder or changes permissions.
package final class CaptureFile {
    package private(set) var file: URL
    package let stagingName: String?
    private let exports: URL
    private let baseFD: Int32
    private var descriptor: Int32
    private var previous: stat?
    private var unchangedSince = ContinuousClock.now
    private var cleanEmptyDirectory = true

    package convenience init(staging: Bool = false) throws {
        try self.init(support: ExportReader.defaultFolder.deletingLastPathComponent().deletingLastPathComponent(),
                      staging: staging)
    }

    package convenience init(resuming token: String) throws {
        try self.init(support: ExportReader.defaultFolder.deletingLastPathComponent().deletingLastPathComponent(),
                      resuming: token)
    }

    package static func isStagingName(_ name: String) -> Bool {
        name.hasPrefix("LINE-") && isGeneratedID(String(name.dropFirst(5)))
    }

    private static func isGeneratedID(_ value: String) -> Bool {
        guard let id = UUID(uuidString: value) else { return false }
        return id.uuidString == value && id.uuid.6 >> 4 == 4 && id.uuid.8 & 0xc0 == 0x80
    }

    /// Recovery only accepts the one pending file in a specific private
    /// subfolder. Never accept a path, scan other exports or open LINE.
    init(support: URL, resuming token: String) throws {
        guard Self.isStagingName(token) else { throw ReadFailure("unsafe_output") }
        exports = support.appendingPathComponent("che-line-mcp/exports", isDirectory: true)
        let root = open(exports.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard root >= 0 else { throw ReadFailure("unsafe_output") }
        let stage = openat(root, token, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard stage >= 0 else { close(root); throw ReadFailure("unsafe_output") }
        let name: String
        do {
            for fd in [root, stage] {
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0
                else { throw ReadFailure("unsafe_output") }
            }
            name = try Self.onlyPendingFile(in: stage)
            var existing = stat()
            guard fstatat(root, name, &existing, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT
            else { throw ReadFailure("output_exists") }
        } catch {
            close(stage)
            close(root)
            throw error
        }
        baseFD = root
        descriptor = stage
        stagingName = token
        cleanEmptyDirectory = false
        file = exports.appendingPathComponent(token, isDirectory: true).appendingPathComponent(name)
        try verifyDirectory()
    }

    private static func onlyPendingFile(in fd: Int32) throws -> String {
        let copy = dup(fd)
        guard copy >= 0 else { throw ReadFailure("unsafe_output") }
        guard let entries = fdopendir(copy) else { close(copy); throw ReadFailure("unsafe_output") }
        defer { closedir(entries) }
        var found: String?
        while true {
            errno = 0
            guard let entry = readdir(entries) else {
                guard errno == 0, let found else { throw ReadFailure("unsafe_output") }
                return found
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(length), as: UTF8.self)
            }
            if name == "." || name == ".." { continue }
            var info = stat()
            guard found == nil, name.hasSuffix(".txt"), isGeneratedID(String(name.dropLast(4))),
                  fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_uid == geteuid(),
                  info.st_nlink == 1, info.st_mode & S_IFMT == S_IFREG else {
                throw ReadFailure("unsafe_output")
            }
            found = name
        }
    }

    init(support: URL, staging: Bool = false) throws {
        let base = try OutputDirectory(root: support, excluding: NativeProbe.storeDirectory)
        let folder = try base.child("che-line-mcp").child("exports")
        exports = URL(fileURLWithPath: folder.path, isDirectory: true)
        let root = open(exports.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard root >= 0 else { throw ReadFailure("unsafe_output") }
        baseFD = root
        if staging {
            let name = "LINE-" + UUID().uuidString
            guard mkdirat(root, name, 0o700) == 0 else { close(root); throw ReadFailure("unsafe_output") }
            stagingName = name
            descriptor = openat(root, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            file = exports.appendingPathComponent(name, isDirectory: true).appendingPathComponent(UUID().uuidString + ".txt")
        } else {
            stagingName = nil
            descriptor = root
            file = exports.appendingPathComponent(UUID().uuidString + ".txt")
        }
        guard descriptor >= 0 else { throw ReadFailure("unsafe_output") }
        try requireAbsent()
    }

    deinit {
        if let stagingName, descriptor >= 0 {
            var pinned = stat(), entry = stat()
            if cleanEmptyDirectory, fstat(descriptor, &pinned) == 0,
               fstatat(baseFD, stagingName, &entry, AT_SYMLINK_NOFOLLOW) == 0,
               pinned.st_dev == entry.st_dev, pinned.st_ino == entry.st_ino {
                // Only removes our own empty staging directory, never a file.
                _ = unlinkat(baseFD, stagingName, AT_REMOVEDIR)
            }
        }
        if descriptor >= 0 && descriptor != baseFD { close(descriptor) }
        close(baseFD)
    }

    private func verifyDirectory() throws {
        try verifyPinned(baseFD, at: exports.path)
        if descriptor != baseFD {
            try verifyPinned(descriptor, at: file.deletingLastPathComponent().path, isDownloads: stagingName == nil)
        }
    }

    private func verifyPinned(_ fd: Int32, at path: String, isDownloads: Bool = false) throws {
        var pinned = stat(), current = stat()
        let check = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard check >= 0 else { throw ReadFailure("unsafe_output") }
        defer { close(check) }
        guard fstat(fd, &pinned) == 0, fstat(check, &current) == 0,
              current.st_ino == pinned.st_ino, current.st_dev == pinned.st_dev,
              current.st_uid == geteuid(), current.st_mode & (isDownloads ? 0o022 : 0o077) == 0
        else { throw ReadFailure("unsafe_output") }
    }

    package static var downloadsFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    package func useDownloads() throws { try useDownloads(in: Self.downloadsFolder) }

    /// Only tests may substitute a sandbox directory. The production caller
    /// cannot select a staging path through CLI arguments or MCP inputs.
    func useDownloads(in directory: URL) throws {
        guard descriptor == baseFD, previous == nil, directory.isFileURL, directory.path != exports.path
        else { throw ReadFailure("unsafe_output") }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw ReadFailure("unsafe_output") }
        var from = stat(), to = stat()
        let original = file
        do {
            guard fstat(fd, &from) == 0, fstat(baseFD, &to) == 0,
                  from.st_dev == to.st_dev, from.st_ino != to.st_ino else { throw ReadFailure("unsafe_output") }
            descriptor = fd
            file = directory.appendingPathComponent(original.lastPathComponent)
            try requireAbsent()
        } catch {
            descriptor = baseFD
            file = original
            close(fd)
            throw error
        }
    }

    /// All downloaders for this account share the pinned private directory.
    /// The lock survives actor reentrancy and is released on process exit.
    package func exclusively<T>(_ body: () throws -> T) throws -> T {
        guard flock(baseFD, LOCK_EX | LOCK_NB) == 0 else { throw ReadFailure("capture_busy") }
        defer { _ = flock(baseFD, LOCK_UN) }
        try verifyDirectory()
        return try body()
    }

    package func requireAbsent() throws {
        try verifyDirectory()
        for directory in Set([descriptor, baseFD]) {
            var info = stat()
            guard fstatat(directory, file.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW) != 0 else {
                throw ReadFailure("output_exists")
            }
            guard errno == ENOENT else { throw ReadFailure("unsafe_output") }
        }
    }

    private func stable(_ a: stat, _ b: stat) -> Bool {
        a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size &&
        a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec
    }

    /// Poll only after Save. Require two equal nonempty file observations and
    /// a valid parsed snapshot. Never return a title, path or message.
    package func verify(minimumQuiet: Duration = .zero) throws -> (messages: Int, skipped: Int)? {
        try verifyDirectory()
        let handle = openat(descriptor, file.lastPathComponent, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if handle < 0, errno == ENOENT { previous = nil; return nil }
        guard handle >= 0 else { throw ReadFailure("unsafe_output") }
        defer { close(handle) }
        var info = stat()
        guard fstat(handle, &info) == 0, info.st_nlink == 1, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid() else { throw ReadFailure("unsafe_output") }
        if info.st_mode & 0o777 != 0o600 {
            guard fchmod(handle, 0o600) == 0 else { throw ReadFailure("unsafe_output") }
        }
        guard let previous, info.st_size > 0, stable(previous, info) else {
            self.previous = info
            unchangedSince = .now
            return nil
        }
        guard unchangedSince.duration(to: .now) >= minimumQuiet else { return nil }
        let counts = try ExportReader(root: file).validateCapture(handle)
        var current = stat()
        try verifyDirectory()
        guard fstatat(descriptor, file.lastPathComponent, &current, AT_SYMLINK_NOFOLLOW) == 0,
              current.st_nlink == 1, current.st_mode & 0o777 == 0o600, stable(info, current),
              current.st_uid == geteuid() else { throw ReadFailure("source_changed") }
        if descriptor != baseFD {
            let name = file.lastPathComponent
            guard renameatx_np(descriptor, name, baseFD, name, UInt32(RENAME_EXCL)) == 0 else {
                throw ReadFailure(errno == EEXIST ? "output_exists" : "output_unavailable")
            }
            cleanEmptyDirectory = true
            guard fstatat(baseFD, name, &current, AT_SYMLINK_NOFOLLOW) == 0,
                  stable(info, current), current.st_nlink == 1, current.st_uid == geteuid(),
                  current.st_mode & 0o777 == 0o600 else {
                throw ReadFailure("source_changed")
            }
        }
        return counts
    }
}
