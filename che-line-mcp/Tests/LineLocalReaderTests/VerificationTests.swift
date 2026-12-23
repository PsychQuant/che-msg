import Foundation
import Testing
@testable import LineLocalReader

struct VerificationTests {
    // spectra-scenario: line-path0-reader / Verify across page boundaries
    // spectra-scenario: line-path0-reader / Verify across page boundaries / Marker beyond first page
    @Test func oldestMarkerBeyondFirstPage() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            try makeTestDatabase(root, sql: """
                WITH RECURSIVE ids(n) AS (SELECT 3 UNION ALL SELECT n+1 FROM ids WHERE n<1051)
                INSERT INTO messages SELECT 'a1','c7','m'||n,1700000001000+n,'newer',NULL,NULL FROM ids;
                """)
            let reader = NativeReader(directory: root)
            let verified = try reader.verify(testScope)
            let chat = try verified.snapshot().chat("c7")
            #expect(chat.messages.count == 1051 && chat.messages.last?.messageID == "m1")
            try makeTestDatabase(root, sql: "UPDATE messages SET text='LINE-LOCAL-EXAMPLE-42' WHERE message_id='m1051'")
            #expect(throws: ReadFailure("test_marker_ambiguous")) { try reader.verify(testScope) }
        }
    }

    @Test func verifyWithoutARegisteredMCPTool() throws {
        try withScratch { root in
            try makeTestDatabase(root)
            let reader = NativeReader(directory: root)
            #expect(throws: ReadFailure("test_scope_required")) { try reader.verify(nil) }
            let proof = try reader.verify(testScope)
            let checked = try proof.snapshot()
            #expect(checked.accountID == "a1")
            #expect(checked.chats.map(\.chatID) == ["c7"])
            #expect(proof.status().reason == "ready")
            let report = String(decoding: try lineJSON(proof.status()), as: UTF8.self)
            for hidden in ["a1", "c7", "小晴", "EXAMPLE", testStore, root.path] {
                #expect(!report.contains(hidden))
            }
            try makeTestDatabase(root, sql: "DELETE FROM messages WHERE message_id = 'm1';")
            #expect(throws: ReadFailure("source_changed")) { try proof.snapshot() }
            #expect(proof.status().reason == "source_changed")
        }
    }

    // spectra-scenario: line-path0-reader / Gate the read interface / Missing marker
    @Test func missingDuplicateOrIncomplete() throws {
        for (sql, reason) in [
            ("UPDATE messages SET text = 'absent';", "test_marker_missing"),
            ("UPDATE messages SET text = 'LINE-LOCAL-EXAMPLE-42';", "test_marker_ambiguous"),
            ("UPDATE messages SET text = NULL WHERE message_id = 'm2';", "incomplete_test"),
        ] {
            try withScratch { root in
                try makeTestDatabase(root)
                try makeTestDatabase(root, sql: sql)
                #expect(throws: ReadFailure(reason)) {
                    try NativeReader(directory: root).verify(testScope)
                }
            }
        }
    }

    @Test func blockedBeforeTouchingFiles() throws {
        for state in [LineAppState.running, .unknown] {
            let reader = NativeReader(directory: URL(fileURLWithPath: "/unavailable"), state: { state })
            #expect(throws: ReadFailure(state == .running ? "line_running" : "line_state_unknown")) {
                try reader.verify(testScope)
            }
        }
    }
}
