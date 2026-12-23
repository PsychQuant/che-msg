import Darwin
import Foundation

/// A trusted Swift host owns the connection, starts the transaction and
/// invokes the synchronous callback exactly once before releasing it.
/// Pass the connection and the sqlite3_sourceid() pointer from its own engine.
/// Do not pass a key, a connection owned by a different process or a copied
/// source-id string. The arguments must remain valid until the callback returns.
public protocol AuthorizedSQLiteSession: Sendable {
    func withReadTransaction<T>(_ use: (OpaquePointer, UnsafePointer<CChar>) throws -> T) throws -> T
}

package struct NativeScope: Sendable {
    package let account: String
    package let chat: String

    package init(account: String, chat: String) {
        self.account = account
        self.chat = chat
    }
}

package struct NativeReader: Sendable {
    let directory: URL
    let state: @Sendable () -> LineAppState
    private let session: (any AuthorizedSQLiteSession)?

    package init(session: (any AuthorizedSQLiteSession)? = nil) {
        directory = NativeProbe.storeDirectory
        state = { LineAppState.current() }
        self.session = session
    }

    init(directory: URL, session: (any AuthorizedSQLiteSession)? = nil,
         state: @escaping @Sendable () -> LineAppState = { .closed }) {
        self.directory = directory
        self.state = state
        self.session = session
    }

    /// A check performed before requesting account or chat IDs. No body query.
    package func checkSchema(matching expected: String? = nil) throws -> String {
        try inspect(matching: expected) { store, revision in
            _ = try store.layout()
            return revision
        }
    }

    package func snapshot(_ scope: NativeScope, matching expected: String? = nil) throws -> AccountSnapshot {
        try inspect(matching: expected) { store, revision in
            try store.read(scope, revision: revision)
        }
    }

    private func inspect<T>(matching expected: String?, _ operation: (ReadOnlyStore, String) throws -> T) throws -> T {
        if let reason = state().refusal { throw ReadFailure(reason) }
        let folder = open(directory.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_DIRECTORY)
        guard folder >= 0 else { throw ReadFailure(NativeProbe.failure(errno)) }
        defer { close(folder) }
        let name = try Self.primary(in: folder)
        let file = openat(folder, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else { throw ReadFailure(NativeProbe.failure(errno)) }
        defer { close(file) }

        func version() throws -> String {
            var info = stat(), entry = stat(), parent = stat(), parentEntry = stat()
            guard fstat(file, &info) == 0,
                  fstatat(folder, name, &entry, AT_SYMLINK_NOFOLLOW) == 0,
                  fstat(folder, &parent) == 0, lstat(directory.path, &parentEntry) == 0,
                  info.st_dev == entry.st_dev, info.st_ino == entry.st_ino,
                  parent.st_dev == parentEntry.st_dev, parent.st_ino == parentEntry.st_ino else {
                throw ReadFailure("source_changed")
            }
            guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                  info.st_uid == geteuid() else { throw ReadFailure("unsafe_source") }
            // immutable=1 is safe only if no uncheckpointed changes are ignored.
            for suffix in ["-wal", "-journal"] {
                var sidecar = stat()
                if fstatat(folder, name + suffix, &sidecar, AT_SYMLINK_NOFOLLOW) == 0 {
                    guard sidecar.st_mode & S_IFMT == S_IFREG && sidecar.st_nlink == 1 else {
                        throw ReadFailure("unsafe_source")
                    }
                    guard sidecar.st_size == 0 else { throw ReadFailure("store_busy") }
                } else if errno != ENOENT { throw ReadFailure(NativeProbe.failure(errno)) }
            }
            return "\(info.st_dev):\(info.st_ino):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec):\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)"
        }

        let before = try version()
        if let expected, expected != before { throw ReadFailure("source_changed") }
        var info = stat()
        guard fstat(file, &info) == 0 else { throw ReadFailure(NativeProbe.failure(errno)) }
        guard info.st_size >= 16 else { throw ReadFailure("short_header") }
        let url = directory.appendingPathComponent(name)
        // Record failures only after rechecking the process and file state.
        // A concurrent restart or replacement can invalidate the diagnosis.
        let outcome = Result<T, Error> {
            guard let session else {
                // --check classifies headers; explicit native verification
                // lets the read-only SQLite engine decide whether it can open.
                return try operation(ReadOnlyStore(url: url), before)
            }
            // A host-supplied transaction is an explicit choice. Never switch
            // to a second connection or another file when a loan is rejected.
            var called = false
            do {
                let value = try session.withReadTransaction { connection, engine in
                    guard !called else { throw ReadFailure("unsafe_session") }
                    called = true
                    guard state() == .closed else { throw ReadFailure("line_state_changed") }
                    guard try version() == before else { throw ReadFailure("source_changed") }
                    return try ReadOnlyStore.withAuthorized(connection, engine: engine, file: url) {
                        try operation($0, before)
                    }
                }
                guard called else { throw ReadFailure("unsafe_session") }
                return value
            } catch let failure as ReadFailure {
                throw failure
            } catch {
                throw ReadFailure("unsafe_session")
            }
        }
        guard state() == .closed else { throw ReadFailure("line_state_changed") }
        guard try version() == before, try Self.primary(in: folder) == name else {
            throw ReadFailure("source_changed")
        }
        return try outcome.get()
    }

    private static func primary(in folder: Int32) throws -> String {
        // Independent offsets for the before/after directory checks.
        let stream = openat(folder, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard stream >= 0 else { throw ReadFailure(NativeProbe.failure(errno)) }
        guard let dir = fdopendir(stream) else {
            let reason = NativeProbe.failure(errno)
            close(stream)
            throw ReadFailure(reason)
        }
        defer { closedir(dir) }
        var match: String?
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                if errno != 0 { throw ReadFailure(NativeProbe.failure(errno)) }
                break
            }
            let length = Int(entry.pointee.d_namlen)
            guard length == 36 else { continue }
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(length), as: UTF8.self)
            }
            if NativeProbe.isPrimaryName(name) {
                guard match == nil else { throw ReadFailure("multiple_stores") }
                match = name
            }
        }
        guard let match else { throw ReadFailure("store_missing") }
        var info = stat()
        guard fstatat(folder, match, &info, AT_SYMLINK_NOFOLLOW) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw ReadFailure("unsafe_source")
        }
        return match
    }
}
