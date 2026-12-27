import CTDLibSQLite
import XCTest
@testable import TelegramAllLib

/// Which TDLib version the local reader checks while the sync process holds TDLib, and the `user_version`
/// the sync process reports (PsychQuant/che-msg#62). Everything runs on a private copy of the fixture.
final class SyncWriterVersionTests: XCTestCase {
    /// What `getChats` does: "answers", or the reason and description of its error.
    private func outcome(_ reader: LocalTDLibReader) throws -> (reason: String, description: String) {
        do {
            _ = try reader.getChats(limit: 1)
            return ("answers", "")
        } catch let error as LocalReaderError {
            return (error.reason, error.description)
        }
    }

    // spectra-scenario: telegram-local-reader / The writer's TDLib version decides / whose version is checked
    func testTheVersionOfTheProcessThatWritesIsChecked() throws {
        let verified = "cb863c16", other = "0123abcd"
        let rows: [(state: SyncProcessState?, expected: String)] = [
            (SyncFixture.state(version: "1.8.60", commit: verified), "answers"),
            (SyncFixture.state(version: "1.8.61", commit: other), "unsupported_tdlib_version"),
            (SyncFixture.state(version: "1.8.60", commit: other), "unsupported_tdlib_version"),
            (SyncFixture.state(pid: 5151, version: "1.8.61", commit: other), "answers"),
            (nil, "answers"),
        ]
        let database = try LocalReaderFixture.copy(for: self)
        for (index, row) in rows.enumerated() {
            let cache = try SyncFixture.directory(for: self)
            try SyncFixture.holdLock(in: cache, asPid: 4242, for: self)
            if let state = row.state { try SyncStateFile(cacheDirectory: cache).write(state) }
            let holder = SyncHolder(cacheDirectory: cache)
            let result = try outcome(LocalTDLibReader(directory: database.path, syncProcess: { holder.current() }))
            XCTAssertEqual(result.reason, row.expected, "row \(index)")
            if index == 1 {
                XCTAssertTrue(result.description.contains("1.8.61") && result.description.contains("4242"), result.description)
            }
        }
    }

    /// The database itself is checked in either case.
    func testTheUserVersionOfTheDatabaseIsStillChecked() throws {
        let database = try LocalReaderFixture.copy(for: self)
        let writer = try LocalReaderFixture.openAsWriter(database)
        XCTAssertEqual(tdsqlite3_exec(writer, "PRAGMA user_version = 15", nil, nil, nil), TDSQLITE_OK)
        tdsqlite3_close(writer)
        let result = try outcome(LocalTDLibReader(directory: database.path, syncProcess: { SyncFixture.state() }))
        XCTAssertEqual(result.reason, "unsupported_tdlib_version")
        XCTAssertTrue(result.description.contains("15"), result.description)
    }

    // MARK: - user_version of the state file

    /// The key is read before TDLib opens; the version afterwards, while TDLib has the database open.
    func testTheUserVersionIsReadWhileTDLibHasTheDatabaseOpen() throws {
        let database = try LocalReaderFixture.copy(for: self)
        let source = TDLibUserVersion(directory: database.path)
        XCTAssertNil(source.read(), "without a -wal file nobody has the database open")

        let writer = try LocalReaderFixture.openAsWriter(database)
        defer { tdsqlite3_close(writer) }
        XCTAssertEqual(tdsqlite3_exec(writer, "INSERT INTO common (k, v) VALUES ('test-writer', x'00')", nil, nil, nil), TDSQLITE_OK)
        XCTAssertEqual(source.read(), 14)
        XCTAssertEqual(tdsqlite3_exec(writer, "PRAGMA user_version = 15", nil, nil, nil), TDSQLITE_OK)
        XCTAssertEqual(source.read(), 15, "whatever the version is, not only the verified one")
    }

    func testADirectoryWithoutADatabaseHasNoUserVersion() throws {
        XCTAssertNil(TDLibUserVersion(directory: try SyncFixture.directory(for: self).path).read())
    }
}
