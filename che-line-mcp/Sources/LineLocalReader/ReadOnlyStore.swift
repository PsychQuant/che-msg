import Foundation
import SQLite3

/// Reader for a narrowly recognizable relational layout. The schema is
/// checked on every open. Finding a SQLite file is not evidence of a match.
final class ReadOnlyStore {
    private let handle: OpaquePointer
    private let ownsHandle: Bool

    /// Synchronous bridge for a trusted in-process provider that has already
    /// opened a read-only transaction. Never accept handles over MCP or a CLI.
    /// Compare engine identity before dereferencing anything from the caller.
    static func withAuthorized<T>(_ connection: OpaquePointer, engine: UnsafePointer<CChar>, file: URL,
                                  _ use: (ReadOnlyStore) throws -> T) throws -> T {
        guard engine == sqlite3_sourceid(), sqlite3_db_readonly(connection, "main") == 1,
              sqlite3_get_autocommit(connection) == 0,
              let path = sqlite3_db_filename(connection, "main"),
              file.path.withCString({ strcmp(path, $0) == 0 }) else {
            throw ReadFailure("unsafe_session")
        }
        var moved: Int32 = 1
        guard sqlite3_file_control(connection, "main", SQLITE_FCNTL_HAS_MOVED, &moved) == SQLITE_OK,
              moved == 0 else { throw ReadFailure("unsafe_session") }
        let store = ReadOnlyStore(borrowing: connection)
        for (pragma, expected) in [("PRAGMA query_only", Int32(1)), ("PRAGMA trusted_schema", Int32(0))] {
            var setting: Int32?
            try store.rows(pragma) { setting = sqlite3_column_int($0.statement, 0) }
            guard setting == expected else { throw ReadFailure("unsafe_session") }
        }
        return try use(store)
    }

    private init(borrowing connection: OpaquePointer) {
        handle = connection
        ownsHandle = false
    }

    /// Only expose reviewed result classes. SQLite's diagnostic text can
    /// contain filenames and schema or application data.
    private static func openingFailure(_ code: Int32) -> ReadFailure {
        switch code & 0xff {
        case SQLITE_NOTADB: return ReadFailure("sqlite_notadb")
        case SQLITE_CORRUPT: return ReadFailure("sqlite_corrupt")
        case SQLITE_BUSY, SQLITE_LOCKED: return ReadFailure("store_busy")
        case SQLITE_PERM, SQLITE_AUTH: return ReadFailure("permission_denied")
        case SQLITE_IOERR: return ReadFailure("read_failed")
        default: return ReadFailure("open_failed")
        }
    }

    init(url: URL) throws {
        var connection: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_PRIVATECACHE | SQLITE_OPEN_NOFOLLOW
        let uri = url.absoluteString + "?mode=ro&immutable=1"
        let rc = sqlite3_open_v2(uri, &connection, flags, nil)
        guard rc == SQLITE_OK, let connection, sqlite3_db_readonly(connection, "main") == 1 else {
            sqlite3_close_v2(connection)
            throw Self.openingFailure(rc)
        }
        sqlite3_limit(connection, SQLITE_LIMIT_ATTACHED, 0)
        sqlite3_limit(connection, SQLITE_LIMIT_LENGTH, 8 * 1024 * 1024)
        // sqlite3_open_v2 alone can succeed without parsing the first page.
        // Require a real catalog read before any lookup of an application table.
        let options = """
            PRAGMA trusted_schema=OFF;
            PRAGMA query_only=ON;
            PRAGMA temp_store=MEMORY;
            BEGIN;
            SELECT 1 FROM main.sqlite_schema LIMIT 1;
            """
        let catalog = sqlite3_exec(connection, options, nil, nil, nil)
        guard catalog == SQLITE_OK else {
            sqlite3_close_v2(connection)
            throw Self.openingFailure(catalog)
        }
        handle = connection
        ownsHandle = true
    }

    deinit {
        if ownsHandle { sqlite3_close_v2(handle) }
    }

    private struct Row {
        let statement: OpaquePointer

        func string(_ index: Int32, allowInteger: Bool = false) throws -> String? {
            let type = sqlite3_column_type(statement, index)
            if type == SQLITE_NULL { return nil }
            if type == SQLITE_INTEGER && allowInteger {
                return String(sqlite3_column_int64(statement, index))
            }
            guard type == SQLITE_TEXT, let bytes = sqlite3_column_text(statement, index) else {
                throw ReadFailure("invalid_record")
            }
            let buffer = UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, index)))
            guard let result = String(bytes: buffer, encoding: .utf8), !result.contains("\0") else {
                throw ReadFailure("invalid_record")
            }
            return result
        }

        func id(_ index: Int32) throws -> String {
            guard let value = try string(index, allowInteger: true), !value.isEmpty,
                  value.utf8.count <= 4096 else { throw ReadFailure("invalid_record") }
            return value
        }

        func date(_ index: Int32, milliseconds: Bool) throws -> Date {
            guard sqlite3_column_type(statement, index) == SQLITE_INTEGER else {
                throw ReadFailure("invalid_record")
            }
            let raw = sqlite3_column_int64(statement, index)
            let epoch = Double(raw) / (milliseconds ? 1000 : 1)
            guard epoch >= 0 && epoch < 253402300800 else { throw ReadFailure("invalid_record") }
            return Date(timeIntervalSince1970: epoch)
        }
    }

    private func rows(_ sql: String, _ values: [String] = [], each: (Row) throws -> Void) throws {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        guard rc == SQLITE_OK, let stmt, sqlite3_stmt_readonly(stmt) == 1,
              sqlite3_bind_parameter_count(stmt) == values.count else {
            throw ReadFailure("unsupported_schema")
        }
        for (offset, value) in values.enumerated() {
            let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard !value.isEmpty, !value.contains("\0"), value.utf8.count <= 4096,
                  sqlite3_bind_text(stmt, Int32(offset + 1), value, -1, copied) == SQLITE_OK else {
                throw ReadFailure("invalid_arguments")
            }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return
            case SQLITE_ROW: try each(Row(statement: stmt))
            case SQLITE_BUSY, SQLITE_LOCKED: throw ReadFailure("store_busy")
            case SQLITE_TOOBIG: throw ReadFailure("snapshot_too_large")
            default: throw ReadFailure("read_failed")
            }
        }
    }

    struct Layout {
        let chats, messages: String
        let chatAccount, chatID, title: String
        let messageAccount, parentID, messageID, sent, body: String
        let senderID, senderName: String?
        let milliseconds: Bool
    }

    // Only ASCII spellings of a closed set of names can enter SQL as identifiers.
    // Values such as an account or chat ID always use bound parameters.
    private func match(_ names: [String], _ allowed: Set<String>, optional: Bool = false) throws -> String? {
        let matches = names.filter {
            $0.utf8.count <= 64 && $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || $0 == 95 }
                && allowed.contains($0.lowercased().replacingOccurrences(of: "_", with: ""))
        }
        if matches.isEmpty && optional { return nil }
        guard let value = matches.first, matches.count == 1 else { throw ReadFailure("unsupported_schema") }
        return value
    }

    private func fields(_ table: String) throws -> [String] {
        var names = [String]()
        try rows("SELECT name FROM pragma_table_xinfo(?, 'main') WHERE hidden = 0", [table]) { row in
            names.append(try row.id(0))
        }
        return names
    }

    func layout() throws -> Layout {
        var tables = [String]()
        try rows("SELECT name FROM pragma_table_list WHERE schema = 'main' AND type = 'table'") { row in
            tables.append(try row.id(0))
        }
        func required(_ names: [String], _ allowed: Set<String>) throws -> String {
            guard let name = try match(names, allowed) else { throw ReadFailure("unsupported_schema") }
            return "\"\(name)\""
        }
        func optional(_ names: [String], _ allowed: Set<String>) throws -> String? {
            try match(names, allowed, optional: true).map { "\"\($0)\"" }
        }
        guard let chats = try match(tables, ["chat", "chats", "chatrooms"]),
              let messages = try match(tables, ["message", "messages", "chatmessages"]) else {
            throw ReadFailure("unsupported_schema")
        }
        let c = try fields(chats), m = try fields(messages)
        let sent = try required(m, ["sentatms", "sentatseconds"])
        return try Layout(
            chats: "\"\(chats)\"", messages: "\"\(messages)\"",
            chatAccount: required(c, ["accountid"]), chatID: required(c, ["chatid", "id"]),
            title: required(c, ["title", "name"]),
            messageAccount: required(m, ["accountid"]), parentID: required(m, ["chatid"]),
            messageID: required(m, ["messageid", "id"]), sent: sent, body: required(m, ["text", "body"]),
            senderID: optional(m, ["senderid"]), senderName: optional(m, ["sendername"]),
            milliseconds: sent.lowercased().replacingOccurrences(of: "_", with: "").contains("ms"))
    }

    func read(_ scope: NativeScope, revision: String) throws -> AccountSnapshot {
        let shape = try layout()
        let ids = [scope.account, scope.chat]
        func predicate(_ account: String, _ chat: String) -> String {
            "CAST(\(account) AS TEXT) COLLATE BINARY = ? AND CAST(\(chat) AS TEXT) COLLATE BINARY = ?"
        }
        let list = """
            SELECT \(shape.title) FROM main.\(shape.chats)
            WHERE \(predicate(shape.chatAccount, shape.chatID)) LIMIT 2
            """
        var found = false
        var title: String?
        try rows(list, ids) { row in
            guard !found else { throw ReadFailure("identity_ambiguous") }
            title = try row.string(0)
            found = true
        }
        guard found else { throw ReadFailure("chat_not_found") }
        let sql = """
            SELECT \(shape.messageID), \(shape.sent), \(shape.body),
                   \(shape.senderID ?? "NULL"), \(shape.senderName ?? "NULL")
            FROM main.\(shape.messages)
            WHERE \(predicate(shape.messageAccount, shape.parentID))
            ORDER BY \(shape.sent) ASC, \(shape.messageID) COLLATE BINARY ASC
            """
        var messages = [Message]()
        var seen = Set<String>()
        var bytes = 0
        try rows(sql, ids) { row in
            let id = try row.id(0)
            guard seen.insert(id).inserted else { throw ReadFailure("identity_ambiguous") }
            let sender = try Person(row.string(3, allowInteger: true), row.string(4))
            let text = try row.string(2)
            bytes += id.utf8.count + (text?.utf8.count ?? 0)
            bytes += (sender.userID?.utf8.count ?? 0) + (sender.displayName?.utf8.count ?? 0)
            guard messages.count < 100_000, bytes <= 64 * 1024 * 1024 else {
                throw ReadFailure("snapshot_too_large")
            }
            let date = try row.date(1, milliseconds: shape.milliseconds)
            messages.append(Message(id, at: date, order: messages.count, text: text, sender: sender))
        }
        let chat = Chat(scope.chat, title: title, messages: messages)
        return AccountSnapshot(scope.account, revision: revision, timeZone: .current, chats: [chat])
    }
}
