import Foundation
import CheMCPKit
import SQLite3
import Testing
import os
@testable import LineLocalReader
@testable import CheLineMCPCore

struct NativeServiceTests {
    private struct Host: AuthorizedSQLiteSession {
        let file: URL
        let uses = OSAllocatedUnfairLock(initialState: 0)

        func withReadTransaction<T>(_ use: (OpaquePointer, UnsafePointer<CChar>) throws -> T) throws -> T {
            uses.withLock { $0 += 1 }
            var handle: OpaquePointer?
            try #require(sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
            let connection = try #require(handle)
            defer { sqlite3_close(connection) }
            try #require(sqlite3_exec(connection, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON; BEGIN",
                                      nil, nil, nil) == SQLITE_OK)
            defer { #expect(sqlite3_exec(connection, "ROLLBACK", nil, nil, nil) == SQLITE_OK) }
            return try use(connection, sqlite3_sourceid())
        }
    }

    @Test func reportOnlyEvidenceActuallyCollected() async throws {
        for (reason, stage) in [("line_running", "app_state"), ("unrecognized_header", "file_format"),
                                ("sqlite_notadb", "file_format"), ("sqlite_corrupt", "file_format"),
                                ("unsupported_schema", "schema"), ("test_scope_required", "scope"),
                                ("test_marker_missing", "verification")] {
            let service = LineService.native(.failure(ReadFailure(reason)))
            let result = try await service.call("get_local_status", arguments: [:])
            let status = try #require(result.structuredContent?.objectValue)
            #expect(status["blocked_at"]?.stringValue == stage)
            #expect(status["reader_status"] == "blocked")
            #expect(status["primary_count"] == nil && status["sqlite_headers"] == nil)
        }
        let service = LineService.native(.failure(ReadFailure("/secret/DO-NOT-LOG")))
        let error = try await service.call("get_local_status", arguments: [:])
        #expect(!String(describing: error).contains("DO-NOT-LOG"))
        #expect(error.structuredContent?.objectValue?["reason"] == "unknown")
    }

    // spectra-scenario: line-path0-reader / Gate the read interface
    // spectra-scenario: line-path0-reader / Gate the read interface / Missing marker
    @Test(arguments: [false, true])
    func onlyVerifiedReaderGetsItsScopedRoutes(borrowed: Bool) async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent(String(repeating: "b", count: 32) + ".edb")
        func execute(_ sql: String) throws {
            var db: OpaquePointer?
            try #require(sqlite3_open(file.path, &db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        }
        try execute("""
          CREATE TABLE chats(account_id TEXT, chat_id TEXT, title TEXT);
          CREATE TABLE messages(account_id TEXT, chat_id TEXT, message_id TEXT, sent_at_ms INTEGER, text TEXT);
          INSERT INTO chats VALUES ('a1','c7','讀書會'),('a2','c7','其他帳號'),('a1','c8','另一群');
          INSERT INTO messages VALUES ('a2','c7','m1',1700000000000,'LINE-LOCAL-EXAMPLE-42');
          """)
        let host = Host(file: file)
        let reader = NativeReader(directory: root, session: borrowed ? host : nil)
        let scope = NativeScope(account: "a1", chat: "c7")
        let denied = LineServer.nativeService(reader: reader, scope: scope)
        #expect(await denied.tools.map(\.name) == ["get_local_status"])
        let rejected = try await denied.call("get_local_status", arguments: [:])
        #expect(rejected.structuredContent?.objectValue?["reason"] == "test_marker_missing")
        try execute("INSERT INTO messages VALUES ('a1','c7','m1',1700000000000,'LINE-LOCAL-EXAMPLE-42');")
        let active = LineServer.nativeService(reader: reader, scope: scope)
        let tools = await active.tools
        #expect(Set(tools.map(\.name)) == ["get_local_status", "get_chat", "get_chats", "search_chats",
                                         "get_chat_history", "search_messages"])
        #expect(tools.allSatisfy { $0.annotations.readOnlyHint == true })
        let ok = try await active.call("get_local_status", arguments: [:])
        #expect(ok.structuredContent?.objectValue?["can_read_messages"] == true)
        #expect(!String(describing: ok).contains("EXAMPLE"))
        let list = try await active.call("get_chats", arguments: [:])
        #expect(list.structuredContent?.objectValue?["items"]?.arrayValue?.count == 1)
        for op in ["get_chat_history", "search_messages"] {
            var args: [String: Value] = ["chat_id": "c7"]
            if op == "search_messages" { args["query"] = "LOCAL-EXAMPLE" }
            let result = try await active.call(op, arguments: args)
            #expect(result.structuredContent?.objectValue?["items"]?.arrayValue?.first?.objectValue?["message_id"] == "m1")
        }
        let prior = host.uses.withLock { $0 }
        #expect(borrowed == (prior > 0))
        let crossAccount = try await active.call("get_chats", arguments: ["account_id": "a2"])
        #expect(crossAccount.isError == true)
        let crossChat = try await active.call("get_chat", arguments: ["chat_id": "c8"])
        #expect(crossChat.isError == true)
        #expect(host.uses.withLock { $0 } == prior)
        try execute("UPDATE messages SET text='updated';")
        let stale = try await active.call("get_chat_history", arguments: ["chat_id": "c7"])
        #expect(stale.structuredContent?.objectValue?["reason"] == "source_changed")
        #expect(!String(describing: stale).contains("updated"))
    }
}
