import Darwin
import Foundation

/// The directory of one account in the chat cache, reached from `root` one component at a time. Each is
/// opened relative to the descriptor of the one above and without following a symbolic link, so that what
/// was checked is what is used.
struct CacheDirectory: Sendable {
    let root: URL
    /// The directories below the root.
    let names: [String]
    let owner: uid_t

    /// The account's directory, or nil when it does not exist and `creating` is false. Where it could not be
    /// written, or not be made, it is `unwritable` for reading as well: a cache that answers from what is
    /// there but keeps nothing new would go on giving the same old answer.
    func open(creating: Bool) throws(CacheUnavailable) -> CacheFolder? {
        // The directory that holds the root is the user's home, which may itself be reached by a link.
        let home = Darwin.open(root.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard home >= 0 else { throw .unwritable }
        var folder = CacheFolder(descriptor: home, owner: owner)
        for (depth, name) in ([root.lastPathComponent] + names).enumerated() {
            guard let next = try folder.subfolder(name, creating: creating) else { return nil }
            folder = next
            if depth == 0, creating { try folder.writeIfMissing(Data("*\n".utf8), to: ".gitignore") }
        }
        guard folder.isWritable else { throw .unwritable }
        return folder
    }
}

/// An open directory of the cache. Closes its descriptor when released.
final class CacheFolder {
    enum Content {
        case missing
        /// Something other than a regular file has the name.
        case notAFile
        case data(Data)
    }

    private let descriptor: Int32
    private let owner: uid_t

    init(descriptor: Int32, owner: uid_t) {
        self.descriptor = descriptor
        self.owner = owner
    }

    deinit { close(descriptor) }

    var isWritable: Bool { faccessat(descriptor, ".", W_OK | X_OK, AT_EACCESS) == 0 }

    /// The directory `name`, the user's own and closed to others; nil when it is missing and not `creating`.
    func subfolder(_ name: String, creating: Bool) throws(CacheUnavailable) -> CacheFolder? {
        var opened = openat(descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if opened < 0, errno == ENOENT {
            guard isWritable else { throw .unwritable }
            if !creating { return nil }
            // Another process may make it at the same moment, which is as good.
            guard mkdirat(descriptor, name, 0o700) == 0 || errno == EEXIST else { throw .unwritable }
            opened = openat(descriptor, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard opened >= 0 else { throw refusal(of: name) }
        let folder = CacheFolder(descriptor: opened, owner: owner)
        _ = try secure(opened, keeping: 0o700)
        return folder
    }

    func read(_ name: String) throws(CacheUnavailable) -> Content {
        // O_NONBLOCK: a FIFO of that name must not make the call wait for a writer.
        let file = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if file < 0 {
            if errno == ENOENT { return .missing }
            throw refusal(of: name)
        }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        guard try secure(file, keeping: 0o600) == S_IFREG else { return .notAFile }
        do { return .data(try handle.readToEnd() ?? Data()) } catch { throw .unwritable }
    }

    /// Writes a new file next to `name` and renames it over it, so that a reader sees the old content or the
    /// new, never part of one.
    func write(_ data: Data, to name: String) throws(CacheUnavailable) {
        try install(data, as: name, flags: 0)
    }

    /// Leaves what already has the name as it is.
    func writeIfMissing(_ data: Data, to name: String) throws(CacheUnavailable) {
        var info = stat()
        if fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return }
        try install(data, as: name, flags: UInt32(RENAME_EXCL))
    }

    private func install(_ data: Data, as name: String, flags: UInt32) throws(CacheUnavailable) {
        let temporary = ".\(name).\(UUID().uuidString).tmp"
        let file = openat(descriptor, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw .unwritable }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        let written = (try? removeAccessList(file)) != nil && (try? handle.write(contentsOf: data)) != nil
        guard close(file) == 0, written,
              renameatx_np(descriptor, temporary, descriptor, name, flags) == 0 || (flags != 0 && errno == EEXIST) else {
            unlinkat(descriptor, temporary, 0)
            throw .unwritable
        }
        if flags != 0 { unlinkat(descriptor, temporary, 0) }   // only still there when another process was first
    }

    /// Renames a file that cannot be read, never over one that was set aside before.
    func setAside(_ name: String, as other: String) throws(CacheUnavailable) {
        guard renameatx_np(descriptor, name, descriptor, other, UInt32(RENAME_EXCL)) == 0 else {
            throw errno == EEXIST ? .corrupt : .unwritable
        }
    }

    /// Takes the exclusive lock on `.lock`, waiting at most `timeout` seconds: a lock that is free only after
    /// that is not used. Each caller opens the file itself, so calls in one process exclude each other too.
    func lock(timeout: TimeInterval) throws(CacheUnavailable) -> CacheLock {
        // macOS reports ENOENT to some of the callers that create the same file at the same moment; the file
        // is there when they ask again.
        var file: Int32 = -1
        for _ in 0..<100 {
            file = openat(descriptor, ".lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
            if file >= 0 || errno != ENOENT { break }
        }
        guard file >= 0 else { throw refusal(of: ".lock") }
        let lock = CacheLock(descriptor: file)
        guard try secure(file, keeping: 0o600) == S_IFREG else { throw .unwritable }
        let start = DispatchTime.now().uptimeNanoseconds
        while true {
            let taken = flock(file, LOCK_EX | LOCK_NB) == 0
            guard taken || errno == EWOULDBLOCK || errno == EINTR else { throw .unwritable }
            guard TimeInterval(DispatchTime.now().uptimeNanoseconds - start) < timeout * 1_000_000_000 else { throw .busy }
            if taken { return lock }
            usleep(10_000)
        }
    }

    /// Checks that what is open belongs to the user, and that a file has no second name outside the cache,
    /// and takes away the permissions beyond `mode` and every access list entry; returns its file type.
    private func secure(_ file: Int32, keeping mode: mode_t) throws(CacheUnavailable) -> mode_t {
        var info = stat()
        guard fstat(file, &info) == 0 else { throw .unwritable }
        guard info.st_uid == owner, info.st_mode & S_IFMT == S_IFDIR || info.st_nlink <= 1 else { throw .unsafePath }
        // The mode first: an entry of the access list can be what keeps others out.
        let permissions = info.st_mode & 0o7777
        if permissions & ~mode != 0, fchmod(file, permissions & mode) != 0 { throw .unwritable }
        try removeAccessList(file)
        return info.st_mode & S_IFMT
    }

    /// Removes the macOS access list, which can let others in although the mode bits do not: a new file or
    /// directory inherits the entries its parent passes down.
    private func removeAccessList(_ file: Int32) throws(CacheUnavailable) {
        guard let list = acl_get_fd_np(file, ACL_TYPE_EXTENDED) else {
            // ENOENT: it has none. ENOTSUP: the volume has no access lists.
            if errno == ENOENT || errno == ENOTSUP { return }
            throw .unsafePath
        }
        acl_free(UnsafeMutableRawPointer(list))
        guard let empty = acl_init(0) else { throw .unsafePath }
        defer { acl_free(UnsafeMutableRawPointer(empty)) }
        guard acl_set_fd_np(file, empty, ACL_TYPE_EXTENDED) == 0 else { throw .unsafePath }
    }

    /// Why `name` could not be opened.
    private func refusal(of name: String) -> CacheUnavailable {
        var info = stat()
        guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return .unwritable }
        return info.st_mode & S_IFMT == S_IFLNK || info.st_uid != owner ? .unsafePath : .unwritable
    }
}

/// The lock on one account's cache, held until `release()` or the end of the process.
final class CacheLock {
    private var descriptor: Int32

    init(descriptor: Int32) { self.descriptor = descriptor }

    func release() {
        if descriptor >= 0 { close(descriptor) }
        descriptor = -1
    }

    deinit { release() }
}
