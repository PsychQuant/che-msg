import Foundation

/// Proof lives only in the process that read the marker. Only verify(_:) can
/// construct a handle, and subsequent reads must match its database revision.
package struct VerifiedConversation: Sendable {
    fileprivate let source: NativeReader
    package let scope: NativeScope
    fileprivate let revision: String

    fileprivate init(source: NativeReader, scope: NativeScope, revision: String) {
        self.source = source
        self.scope = scope
        self.revision = revision
    }

    package func snapshot() throws -> AccountSnapshot {
        try source.snapshot(scope, matching: revision)
    }

    package func status() -> LocalStatus {
        do {
            _ = try source.checkSchema(matching: revision)
            return .verifiedStore()
        } catch let failure as ReadFailure {
            return .verificationFailed(failure.reason)
        } catch {
            return .verificationFailed("unknown")
        }
    }

    package func lineState() -> LineAppState { source.state() }
}

extension NativeReader {
    /// Explicit host preflight. The marker checks source consistency, not
    /// authorization. The host must select a test account and a single chat.
    package func verify(_ scope: NativeScope?) throws -> VerifiedConversation {
        guard let scope else {
            _ = try checkSchema()
            throw ReadFailure("test_scope_required")
        }
        let marker = "LINE-LOCAL-EXAMPLE-42"
        let queries = QuerySession()
        var revision: String?
        var markerID: String?
        var firstHistory: [Message]?
        for operation in [ReadOperation.history, .history, .search] {
            let account = try snapshot(scope, matching: revision)
            revision = account.revision
            var request = Query(operation, accountID: scope.account, chatID: scope.chat,
                                query: operation == .search ? marker : nil, limit: 1000)
            var rows: [Message] = []
            var cursors = Set<String>()
            repeat {
                let result = try queries.read(request, from: [account])
                guard !result.partial else { throw ReadFailure("incomplete_test") }
                for item in result.items {
                    guard case .message(let message) = item else { throw ReadFailure("invalid_record") }
                    rows.append(message)
                }
                if let next = result.nextCursor {
                    guard !result.items.isEmpty, cursors.insert(next).inserted,
                          rows.count < 100_000 else { throw ReadFailure("incomplete_test") }
                }
                request.cursor = result.nextCursor
            } while request.cursor != nil
            let matches = rows.filter { $0.text == marker }
            guard let found = matches.first else { throw ReadFailure("test_marker_missing") }
            guard matches.count == 1 else { throw ReadFailure("test_marker_ambiguous") }
            if let markerID, found.messageID != markerID { throw ReadFailure("source_changed") }
            markerID = found.messageID
            if operation == .history {
                if let firstHistory {
                    guard firstHistory.elementsEqual(rows, by: {
                        ($0.messageID, $0.sentAt, $0.text) == ($1.messageID, $1.sentAt, $1.text)
                    }) else { throw ReadFailure("source_changed") }
                } else {
                    firstHistory = rows
                }
            }
        }
        guard let revision else { throw ReadFailure("incomplete_test") }
        return VerifiedConversation(source: self, scope: scope, revision: revision)
    }
}
