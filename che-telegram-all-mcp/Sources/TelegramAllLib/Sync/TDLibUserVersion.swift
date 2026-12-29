import CTDLibSQLite
import Foundation

/// `PRAGMA user_version` of `db.sqlite` for the state file of the sync process, which has TDLib itself open.
///
/// Create it before TDLib opens: the SQLite key is in `td.binlog`, which TDLib keeps locked with a POSIX lock,
/// and a process drops that lock when it closes any descriptor of the file. `db.sqlite` is safe to open
/// afterwards, because this connection uses the same SQLite library as TDLib's.
public struct TDLibUserVersion: Sendable {
    private let database: String
    private let key: Data?

    public init(directory: String) {
        let folder = URL(fileURLWithPath: directory)
        database = folder.appendingPathComponent("db.sqlite").path
        key = try? TDLibBinlogReader.sqliteKey(fromBinlogAt: folder.appendingPathComponent("td.binlog").path)
    }

    /// The version, or nil when it cannot be read: no key, or no `-wal` file, which means that TDLib does not
    /// have the database open. Without that file the connection would take no locks (see `openReadOnly`), and
    /// closing it could drop the ones TDLib holds.
    public func read() -> Int? {
        guard let key, FileManager.default.fileExists(atPath: database + "-wal"),
              let connection = try? TDLibCacheDatabase.openReadOnly(database, key: key) else { return nil }
        defer { tdsqlite3_close(connection) }
        return (try? TDLibCacheDatabase.scalarInt("PRAGMA user_version", in: connection)).map { Int($0) }
    }
}
