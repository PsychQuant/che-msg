import Foundation

// Test-only lifetime: C calls this synchronously on one thread; the loan and
// proof never leave the callback. The host retains ownership of the transaction.
private struct FixtureSession: AuthorizedSQLiteSession, @unchecked Sendable {
    let connection: OpaquePointer
    let engine: UnsafePointer<CChar>

    func withReadTransaction<T>(_ use: (OpaquePointer, UnsafePointer<CChar>) throws -> T) throws -> T {
        try use(connection, engine)
    }
}

@_cdecl("check_fixture_query")
func checkFixtureQuery(_ connection: OpaquePointer, _ engine: UnsafePointer<CChar>) -> Int32 {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let source = FixtureSession(connection: connection, engine: engine)
    let reader = NativeReader(directory: root, session: source)
    guard let proof = try? reader.verify(NativeScope(account: "test", chat: "c7")),
          proof.status().reason == "ready", let account = try? proof.snapshot() else { return 0 }
    let session = QuerySession()
    func ids(_ request: Query) throws -> [String] {
        let page = try session.read(request, from: [account])
        guard !page.partial else { throw ReadFailure("incomplete_test") }
        return try page.items.map {
            guard case let .message(message) = $0 else { throw ReadFailure("invalid_test_row") }
            let expected = message.messageID == "3" ? "LINE-LOCAL-EXAMPLE-42" : "CHECK-LOCAL-42-讀書會"
            guard message.text == expected else { throw ReadFailure("invalid_test_row") }
            return message.messageID
        }
    }
    do {
        let chats = try session.read(Query(.chats), from: [account])
        guard chats.items.count == 1, case let .chat(found) = chats.items[0], found.chatID == "c7" else {
            return 0
        }
        let history = try ids(Query(.history, chatID: found.chatID))
        let hits = try ids(Query(.search, chatID: found.chatID, query: "讀書會"))
        let empty = try ids(Query(.search, chatID: found.chatID, query: "absent"))
        return history == ["2", "1", "3"] && hits == ["2", "1"] && empty.isEmpty ? 1 : 0
    } catch {
        return 0
    }
}
