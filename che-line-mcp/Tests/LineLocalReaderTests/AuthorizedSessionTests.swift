import Foundation
import SQLite3
import Testing
import os
@testable import LineLocalReader

struct AuthorizedSessionTests {
    private struct Loan: AuthorizedSQLiteSession {
        let file: URL
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        var mode = SQLITE_OPEN_READONLY
        var settings = "PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; BEGIN"

        func withReadTransaction<T>(_ use: (OpaquePointer, UnsafePointer<CChar>) throws -> T) throws -> T {
            attempts.withLock { $0 += 1 }
            var pointer: OpaquePointer?
            guard sqlite3_open_v2(file.path, &pointer, mode, nil) == SQLITE_OK, let db = pointer else {
                sqlite3_close(pointer)
                throw ReadFailure("open_failed")
            }
            defer { sqlite3_close(db) }
            try #require(sqlite3_exec(db, settings, nil, nil, nil) == SQLITE_OK)
            defer {
                #expect(sqlite3_get_autocommit(db) == 0)
                #expect(sqlite3_exec(db, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
            }
            return try use(db, sqlite3_sourceid())
        }
    }

    // spectra-scenario: line-path0-reader / Bound authorized session
    @Test func usesTheLoanForEveryRead() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let session = Loan(file: root.appendingPathComponent(testStore))
            let reader = NativeReader(directory: root, session: session)
            let proof = try reader.verify(testScope)
            #expect(session.attempts.withLock { $0 } == 3)
            #expect(proof.status().reason == "ready")
            #expect(try proof.snapshot().chat("c7").messages.count == 2)
            #expect(session.attempts.withLock { $0 } == 5)
            let blocked = NativeReader(directory: root, session: session, state: { .running })
            #expect(throws: ReadFailure("line_running")) { try blocked.verify(testScope) }
            #expect(session.attempts.withLock { $0 } == 5)
        }
    }

    // spectra-scenario: line-path0-reader / Bound authorized session / Different file
    @Test func rejectAnotherDatabaseWithIdenticalRows() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let copy = root.appendingPathComponent("other.sqlite")
            try FileManager.default.copyItem(at: root.appendingPathComponent(testStore), to: copy)
            let reader = NativeReader(directory: root, session: Loan(file: copy))
            #expect(throws: ReadFailure("unsafe_session")) { try reader.verify(testScope) }
        }
    }

    @Test func unsafeConnectionsDoNotFallThroughToPlaintext() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let file = root.appendingPathComponent(testStore)
            for loan in [Loan(file: file, mode: SQLITE_OPEN_READWRITE),
                         Loan(file: file, settings: "PRAGMA trusted_schema=OFF; BEGIN"),
                         Loan(file: file, settings: "PRAGMA query_only=ON; PRAGMA trusted_schema=ON; BEGIN")] {
                let reader = NativeReader(directory: root, session: loan)
                #expect(throws: ReadFailure("unsafe_session")) { try reader.verify(testScope) }
            }
        }
    }

    @Test func revisionMismatchStopsBeforeRequestingALoan() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let session = Loan(file: root.appendingPathComponent(testStore))
            let proof = try NativeReader(directory: root, session: session).verify(testScope)
            let calls = session.attempts.withLock { $0 }
            try makeTestDatabase(root, sql: "UPDATE messages SET text='changed';")
            #expect(proof.status().reason == "source_changed")
            #expect(throws: ReadFailure("source_changed")) { try proof.snapshot() }
            #expect(session.attempts.withLock { $0 } == calls)
        }
    }

    @Test func samePathWithReplacedFileIsNotTheSameTransaction() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let file = root.appendingPathComponent(testStore)
            let old = root.appendingPathComponent("previous")
            try Loan(file: file).withReadTransaction { connection, engine in
                try FileManager.default.moveItem(at: file, to: old)
                try FileManager.default.copyItem(at: old, to: file)
                _ = #expect(throws: ReadFailure("unsafe_session")) {
                    try ReadOnlyStore.withAuthorized(connection, engine: engine, file: file) { _ in
                        Issue.record("the stale handle reached the reader")
                    }
                }
            }
        }
    }
}
