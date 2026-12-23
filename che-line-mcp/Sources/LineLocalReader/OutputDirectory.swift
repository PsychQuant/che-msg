import Darwin
import Foundation

/// Output directories are pinned by descriptor. All descendant names are
/// single components and none is interpreted relative to the process cwd.
final class OutputDirectory {
    private let fd: Int32
    let path: String

    init(root: URL, excluding source: URL) throws {
        // standardizedFileURL can introduce a symlink (/private/tmp -> /tmp).
        // Keep the literal absolute paths and refuse traversal before open.
        let output = root.path
        let sourcePath = source.path
        func simplePath(_ path: String) -> Bool {
            let components = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
            return path.hasPrefix("/") && !path.contains("\0") &&
                components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
        }
        func overlaps(_ a: String, _ b: String) -> Bool {
            let lhs = a.lowercased(), rhs = b.lowercased()
            return lhs == rhs || lhs.hasPrefix(rhs + "/") || rhs.hasPrefix(lhs + "/")
        }
        guard root.isFileURL, source.isFileURL, simplePath(output), simplePath(sourcePath),
              !overlaps(output, sourcePath) else {
            throw ReadFailure("unsafe_output")
        }
        let handle = open(output, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY)
        guard handle >= 0 else { throw ReadFailure("unsafe_output") }
        var info = stat()
        guard fstat(handle, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
            close(handle)
            throw ReadFailure("unsafe_output")
        }
        fd = handle
        path = output
    }

    private init(_ fd: Int32, path: String) {
        self.fd = fd
        self.path = path
    }

    deinit { close(fd) }

    func confirmPrivateLocation() throws {
        let current = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard current >= 0 else { throw ReadFailure("unsafe_output") }
        defer { close(current) }
        var pinned = stat(), live = stat()
        guard fstat(fd, &pinned) == 0, fstat(current, &live) == 0, pinned.st_dev == live.st_dev,
              pinned.st_ino == live.st_ino, live.st_uid == geteuid(), live.st_mode & 0o077 == 0
        else { throw ReadFailure("unsafe_output") }
    }

    private func validate(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains("\0"), name.utf8.count <= 255 else { throw ReadFailure("unsafe_output") }
    }

    func child(_ name: String) throws -> OutputDirectory {
        try validate(name)
        guard mkdirat(fd, name, 0o700) == 0 || errno == EEXIST else {
            throw ReadFailure("output_unavailable")
        }
        let handle = openat(fd, name, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard handle >= 0 else { throw ReadFailure("unsafe_output") }
        var info = stat()
        guard fstat(handle, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            close(handle)
            throw ReadFailure("unsafe_output")
        }
        return OutputDirectory(handle, path: path + "/" + name)
    }

    private func isPrivateFile(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1 &&
            info.st_uid == geteuid() && info.st_mode & 0o077 == 0
    }

    private func exists(_ name: String) throws -> Bool {
        try validate(name)
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) != 0 {
            guard errno == ENOENT else { throw ReadFailure("output_unavailable") }
            return false
        }
        guard isPrivateFile(info) else { throw ReadFailure("unsafe_output") }
        return true
    }

    func withArchiveLock<T>(_ body: () throws -> T) throws -> T {
        let name = ".archive.lock"
        _ = try exists(name)
        let lock = openat(fd, name, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard lock >= 0 else { throw ReadFailure("unsafe_output") }
        defer { close(lock) }
        var info = stat()
        guard fstat(lock, &info) == 0, isPrivateFile(info) else { throw ReadFailure("unsafe_output") }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw ReadFailure("archive_busy") }
        return try body()
    }

    func read(_ name: String, maxSize: Int = 64 * 1024 * 1024) throws -> Data? {
        guard try exists(name) else { return nil }
        let handle = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard handle >= 0 else { throw ReadFailure("unsafe_output") }
        defer { close(handle) }
        var info = stat()
        guard fstat(handle, &info) == 0, isPrivateFile(info), info.st_size >= 0,
              info.st_size <= maxSize else { throw ReadFailure("unsafe_output") }
        var data = Data(count: Int(info.st_size))
        try data.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let n = Darwin.read(handle, base.advanced(by: offset), buffer.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ReadFailure("output_unavailable") }
                offset += n
            }
        }
        return data
    }

    func write(_ name: String, data: Data, replacing: Bool = false) throws {
        let present = try exists(name)
        guard replacing == present else { throw ReadFailure(present ? "output_exists" : "output_changed") }
        let temp = ".line-" + UUID().uuidString
        let handle = openat(fd, temp, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard handle >= 0 else { throw ReadFailure("output_unavailable") }
        defer {
            close(handle)
            unlinkat(fd, temp, 0)
        }
        try data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let n = Darwin.write(handle, base.advanced(by: offset), buffer.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ReadFailure("output_unavailable") }
                offset += n
            }
        }
        guard fsync(handle) == 0,
              renameatx_np(fd, temp, fd, name, replacing ? 0 : UInt32(RENAME_EXCL)) == 0 else {
            throw ReadFailure("output_unavailable")
        }
    }
}
