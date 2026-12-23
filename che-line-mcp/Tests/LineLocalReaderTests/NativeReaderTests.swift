import Darwin
import Foundation
import SQLite3
import Testing
import os
@testable import LineLocalReader

let testStore = "00112233445566778899aabbccddeeff.edb"
let testScope = NativeScope(account: "a1", chat: "c7")

// This is an explicit test contract, not a claim about LINE's private schema.
func makeTestDatabase(_ root: URL, sql: String = """
    CREATE TABLE chats(account_id TEXT, chat_id TEXT, title TEXT);
    CREATE TABLE messages(account_id TEXT, chat_id TEXT, message_id TEXT, sent_at_ms INTEGER,
                          text TEXT, sender_id TEXT, sender_name TEXT);
    INSERT INTO chats VALUES ('a1','c7','測試群'),('a2','c7','不可讀'),('a1','c8','第二個群');
    INSERT INTO messages VALUES
      ('a2','c7','m1',1700000000000,'other account',NULL,NULL),
      ('a1','c8','m1',1700000000000,'other chat',NULL,NULL),
      ('a1','c7','m1',1700000000000,'LINE-LOCAL-EXAMPLE-42','u1','小晴'),
      ('a1','c7','m2',1700000000500,'集合',NULL,NULL);
    """) throws {
    var handle: OpaquePointer?
    try #require(sqlite3_open(root.appendingPathComponent(testStore).path, &handle) == SQLITE_OK)
    defer { sqlite3_close(handle) }
    try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
}

struct NativeReaderTests {
    @Test func borrowedHandleMustBeSameEngineReadOnlyAndTransactional() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let path = root.appendingPathComponent(testStore).path
            for mode in [SQLITE_OPEN_READWRITE, SQLITE_OPEN_READONLY] {
                var pointer: OpaquePointer?
                try #require(sqlite3_open_v2(path, &pointer, mode, nil) == SQLITE_OK)
                let db = try #require(pointer)
                defer { sqlite3_close(db) }
                func read() throws -> AccountSnapshot {
                    try ReadOnlyStore.withAuthorized(db, engine: sqlite3_sourceid(), file: root.appendingPathComponent(testStore)) {
                        try $0.read(testScope, revision: "v1")
                    }
                }
                #expect(throws: ReadFailure("unsafe_session")) { try read() }
                try #require(sqlite3_exec(db, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON; BEGIN", nil, nil, nil) == SQLITE_OK)
                if mode == SQLITE_OPEN_READWRITE {
                    #expect(throws: ReadFailure("unsafe_session")) { try read() }
                } else {
                    _ = "foreign-engine".withCString { name in
                        #expect(throws: ReadFailure("unsafe_session")) {
                            try ReadOnlyStore.withAuthorized(db, engine: name, file: root.appendingPathComponent(testStore)) {
                                try $0.read(testScope, revision: "v1")
                            }
                        }
                    }
                    #expect(try read().chats.first?.messages.count == 2)
                    #expect(sqlite3_get_autocommit(db) == 0)
                }
                #expect(sqlite3_exec(db, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
            }
        }
    }
    // spectra-scenario: line-path0-reader / Read a scoped database
    // spectra-scenario: line-path0-reader / Read a scoped database / Shared conversation ID
    @Test func diskRoundTripScopeAndNoSideEffects() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let db = root.appendingPathComponent(testStore)
            let before = try Data(contentsOf: db)
            let reader = NativeReader(directory: root)
            let account = try reader.snapshot(testScope)
            let again = try reader.snapshot(testScope)
            #expect(again.revision == account.revision)
            #expect(account.accountID == "a1" && account.chats.count == 1)
            let chat = try account.chat("c7")
            #expect(chat.title == "測試群")
            #expect(chat.messages.map(\.messageID) == ["m2", "m1"])
            #expect(chat.messages.last?.sender == Person("u1", "小晴"))
            #expect(chat.messages.first?.sentAt.timeIntervalSince1970 == 1700000000.5)
            let q = QuerySession()
            let history = try q.read(Query(.history, chatID: "c7"), from: [account])
            let hits = try q.read(Query(.search, chatID: "c7", query: "LINE-LOCAL-EXAMPLE-42"), from: [again])
            #expect(history.ids == ["m2", "m1"] && hits.ids == ["m1"])
            #expect(!String(decoding: try lineJSON(history), as: UTF8.self).contains("other"))
            #expect(throws: ReadFailure("chat_not_found")) {
                try reader.snapshot(NativeScope(account: "a1' OR '1'='1", chat: "c7"))
            }
            #expect(try Data(contentsOf: db) == before)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == [testStore])
        }
    }

    // spectra-scenario: line-path0-reader / Refuse unavailable storage
    // spectra-scenario: line-path0-reader / Refuse unavailable storage / Pending local writes
    @Test func neverReadWhileChanging() throws {
        try withScratch { root in
            let db = root.appendingPathComponent(testStore)
            let reader = NativeReader(directory: root)
            for state in [LineAppState.running, .unknown] {
                #expect(throws: ReadFailure(state == .running ? "line_running" : "line_state_unknown")) {
                    try NativeReader(directory: root, state: { state }).snapshot(testScope)
                }
            }
            #expect(throws: ReadFailure("store_missing")) { try reader.snapshot(testScope) }
            try makeTestDatabase(root)
            for ext in ["-wal", "-journal"] {
                let pending = root.appendingPathComponent(testStore + ext)
                try Data([1]).write(to: pending)
                #expect(throws: ReadFailure("store_busy")) { try reader.snapshot(testScope) }
                try FileManager.default.removeItem(at: pending)
            }
            let timer = OSAllocatedUnfairLock(initialState: false)
            let interrupted = NativeReader(directory: root, state: {
                timer.withLock { checked in
                    defer { checked = true }
                    return checked ? .running : .closed
                }
            })
            #expect(throws: ReadFailure("line_state_changed")) { try interrupted.snapshot(testScope) }
            let duplicate = root.appendingPathComponent(String(repeating: "9", count: 32) + ".edb")
            try FileManager.default.copyItem(at: db, to: duplicate)
            #expect(throws: ReadFailure("multiple_stores")) { try reader.snapshot(testScope) }
        }
    }

    @Test func rejectUnsafeAndUnknownFormats() throws {
        try withScratch { root in
            let db = root.appendingPathComponent(testStore)
            let reader = NativeReader(directory: root)
            let outside = root.appendingPathComponent("outside")
            try Data(repeating: 1, count: 80).write(to: outside)
            try FileManager.default.createSymbolicLink(at: db, withDestinationURL: outside)
            #expect(throws: ReadFailure("unsafe_source")) { try reader.snapshot(testScope) }
            try FileManager.default.removeItem(at: db)
            try FileManager.default.linkItem(at: outside, to: db)
            #expect(throws: ReadFailure("unsafe_source")) { try reader.snapshot(testScope) }
            try FileManager.default.removeItem(at: db)
            try Data(repeating: 1, count: 80).write(to: db)
            #expect(NativeProbe(directory: root).inspect().reason == "unrecognized_header")
            #expect(throws: ReadFailure("sqlite_notadb")) { try reader.snapshot(testScope) }
            try FileManager.default.removeItem(at: db)
            try makeTestDatabase(root, sql: "CREATE TABLE _sticker_metadata (_packageId INTEGER);")
            #expect(throws: ReadFailure("unsupported_schema")) { try reader.snapshot(testScope) }
        }
    }

    @Test func engineRejectsUnreadableCatalogWithoutReadingBodiesOrWritingSidecars() throws {
        try withScratch { root in
            let file = root.appendingPathComponent(testStore)
            let reader = NativeReader(directory: root)
            let saved = Data(repeating: 0x41, count: 4096)
            try saved.write(to: file)
            let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
            let date = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            #expect(throws: ReadFailure("sqlite_notadb")) { try reader.verify(nil) }
            #expect(throws: ReadFailure("sqlite_notadb")) { try reader.checkSchema() }
            #expect(try Data(contentsOf: file) == saved)
            #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == date)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == names)

            let switched = OSAllocatedUnfairLock(initialState: false)
            let interrupted = NativeReader(directory: root) {
                switched.withLock { checked in
                    defer { checked = true }
                    return checked ? .running : .closed
                }
            }
            #expect(throws: ReadFailure("line_state_changed")) { try interrupted.verify(nil) }
        }
    }

    @Test func alternateSpellingAndNullableBody() throws {
        try withScratch { root in
            try makeTestDatabase(root, sql: """
                CREATE TABLE Chat (accountId TEXT, chatId TEXT, name TEXT);
                CREATE TABLE Message (accountId TEXT, chatId TEXT, id INTEGER, sentAtSeconds INTEGER, body TEXT);
                INSERT INTO Chat VALUES('a1','c7','測試');
                INSERT INTO Message VALUES('a1','c7',9007199254740993,1700000000,NULL);
                """)
            let a = try NativeReader(directory: root).snapshot(testScope)
            let m = try #require(a.chats.first?.messages.first)
            #expect(m.messageID == "9007199254740993")
            #expect(m.sentAt.timeIntervalSince1970 == 1700000000)
            #expect(m.isOutgoing == nil && m.sender.userID == nil && m.bodyMissing)
        }
    }

    @Test func refuseAmbiguityAndViews() throws {
        for sql in [
            "ALTER TABLE messages ADD COLUMN body TEXT;",
            "ALTER TABLE messages RENAME TO stored; CREATE VIEW messages AS SELECT * FROM stored;",
            "ALTER TABLE chats DROP COLUMN account_id;",
            "ALTER TABLE messages RENAME COLUMN sent_at_ms TO timestamp;",
        ] {
            try withScratch { root in
                try makeTestDatabase(root)
                try makeTestDatabase(root, sql: sql)
                #expect(throws: ReadFailure("unsupported_schema")) {
                    try NativeReader(directory: root).snapshot(testScope)
                }
            }
        }
    }

    @Test func refuseAmbiguousOrMalformedRows() throws {
        for (sql, error) in [
            ("INSERT INTO chats VALUES('a1','c7','duplicate');", "identity_ambiguous"),
            ("INSERT INTO messages SELECT * FROM messages WHERE account_id='a1' AND chat_id='c7';",
             "identity_ambiguous"),
            ("UPDATE messages SET sent_at_ms = 'not-a-date';", "invalid_record"),
            ("UPDATE messages SET text = X'1234';", "invalid_record"),
        ] {
            try withScratch { root in
                try makeTestDatabase(root)
                try makeTestDatabase(root, sql: sql)
                #expect(throws: ReadFailure(error)) { try NativeReader(directory: root).snapshot(testScope) }
            }
        }
    }

    @Test func replacedPathInvalidatesTheRead() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let file = root.appendingPathComponent(testStore)
            let checked = OSAllocatedUnfairLock(initialState: false)
            let reader = NativeReader(directory: root) {
                checked.withLock { firstCheckComplete in
                    if firstCheckComplete {
                        do {
                            let old = root.appendingPathComponent("previous")
                            try FileManager.default.moveItem(at: file, to: old)
                            try FileManager.default.copyItem(at: old, to: file)
                        } catch { Issue.record("could not replace the temporary database") }
                    }
                    firstCheckComplete = true
                    return .closed
                }
            }
            #expect(throws: ReadFailure("source_changed")) { try reader.snapshot(testScope) }
        }
    }
}
