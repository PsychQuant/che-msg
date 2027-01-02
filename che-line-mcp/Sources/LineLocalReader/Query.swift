import Foundation

package enum ReadOperation: String, Sendable, CaseIterable {
    case chats = "get_chats", chat = "get_chat", chatSearch = "search_chats"
    case history = "get_chat_history", search = "search_messages"
    case me = "get_me", user = "get_user", contacts = "get_contacts", members = "get_chat_members"
}

package struct Query: Sendable, Equatable {
    package var operation: ReadOperation
    package var accountID, chatID, userID, query, since, until, from, cursor: String?
    package var limit, maxMessages: Int?

    package init(_ op: ReadOperation, accountID: String? = nil, chatID: String? = nil,
                 userID: String? = nil, query: String? = nil, since: String? = nil,
                 until: String? = nil, from: String? = nil, cursor: String? = nil,
                 limit: Int? = nil, maxMessages: Int? = nil) {
        operation = op
        self.accountID = accountID
        self.chatID = chatID
        self.userID = userID
        self.query = query
        self.since = since
        self.until = until
        self.from = from
        self.cursor = cursor
        self.limit = limit
        self.maxMessages = maxMessages
    }
}

package enum Item: Encodable, Sendable {
    case chat(Chat), message(Message), person(Person)
    package func encode(to encoder: Encoder) throws {
        switch self {
        case let .chat(value): try value.encode(to: encoder)
        case let .message(value): try value.encode(to: encoder)
        case let .person(value): try value.encode(to: encoder)
        }
    }
}

package struct Page: Encodable, Sendable {
    let accessPath: String
    let source: String
    let syncState = "unknown"
    let accountID: String
    let chatID: String?
    let readAt = Date()
    let timezone: String?
    let coverage: [String: Date]?
    let partialReasons: [String]
    let skippedCount: Int
    let items: [Item]
    let nextCursor: String?
    var partial: Bool { !partialReasons.isEmpty }

    enum CodingKeys: String, CodingKey {
        case accessPath, source, syncState, accountID, chatID, readAt, timezone, coverage
        case partial, partialReasons, skippedCount, items, nextCursor, timezoneBasis, attachmentsIncluded, dateBasis
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(accessPath, forKey: .accessPath)
        try c.encode(source, forKey: .source)
        try c.encode(syncState, forKey: .syncState)
        try c.encode(accountID, forKey: .accountID)
        try c.encodeIfPresent(chatID, forKey: .chatID)
        try c.encode(readAt, forKey: .readAt)
        try c.encode(timezone, forKey: .timezone)
        if source == "line-export" || source == "line-background" {
            try c.encode("reader", forKey: .timezoneBasis)
            try c.encode(false, forKey: .attachmentsIncluded)
        }
        if source == "line-background" {
            try c.encode("export_or_observation", forKey: .dateBasis)
        }
        try c.encode(coverage, forKey: .coverage)
        try c.encode(partial, forKey: .partial)
        try c.encode(partialReasons, forKey: .partialReasons)
        try c.encode(skippedCount, forKey: .skippedCount)
        try c.encode(items, forKey: .items)
        try c.encode(nextCursor, forKey: .nextCursor)
    }
}

extension AccountSnapshot {
    package static func select(_ id: String?, from sources: [Self]) throws -> Self {
        guard !sources.isEmpty else { throw ReadFailure("store_missing") }
        guard let id = id ?? (sources.count == 1 ? sources.first?.accountID : nil) else {
            throw ReadFailure("account_required")
        }
        let matches = sources.filter { $0.accountID == id }
        guard let source = matches.first else { throw ReadFailure("account_not_found") }
        guard matches.count == 1, !id.isEmpty, !source.revision.isEmpty else {
            throw ReadFailure("identity_ambiguous")
        }
        return source
    }

    package func chat(_ id: String?) throws -> Chat {
        guard let id, !id.isEmpty else { throw ReadFailure("invalid_arguments") }
        let matches = chats.filter { $0.chatID == id }
        guard let found = matches.first else { throw ReadFailure("chat_not_found") }
        guard matches.count == 1, found.undecodable >= 0,
              Set(found.messages.map(\.messageID)).count == found.messages.count,
              !found.messages.contains(where: { $0.messageID.isEmpty }) else {
            throw ReadFailure("identity_ambiguous")
        }
        return found
    }
}

struct CalendarBounds {
    let start: Date?
    let endExclusive: Date?

    init(_ since: String?, _ until: String?, timeZone: TimeZone?) throws {
        if since == nil, until == nil { start = nil; endExclusive = nil; return }
        guard let timeZone else { throw ReadFailure("timezone_unknown") }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func date(_ value: String) throws -> Date {
            let pieces = value.split(separator: "-", omittingEmptySubsequences: false)
            guard pieces.map(\.count) == [4, 2, 2],
                  pieces.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
                  let y = Int(pieces[0]), y > 0, let m = Int(pieces[1]), let d = Int(pieces[2]),
                  let day = calendar.date(from: DateComponents(year: y, month: m, day: d)),
                  calendar.component(.year, from: day) == y,
                  calendar.component(.month, from: day) == m,
                  calendar.component(.day, from: day) == d else { throw ReadFailure("invalid_arguments") }
            return day
        }
        start = try since.map(date)
        if let until {
            let last = try date(until)
            guard start == nil || start! <= last,
                  let next = calendar.dateInterval(of: .day, for: last)?.end else {
                throw ReadFailure("invalid_arguments")
            }
            endExclusive = next
        } else { endExclusive = nil }
    }

    func includes(_ date: Date) -> Bool {
        if let start, date < start { return false }
        if let endExclusive, date >= endExclusive { return false }
        return true
    }
}

/// Owned by one MCP server actor. The client gets just a random handle:
/// never a serialized filter, message ID or account credential.
package final class QuerySession {
    private struct Continuation {
        let token: String
        let scope: Query
        let revision: String
        let zone: String?
        let anchor: String?
        let offset: Int
    }
    private var cursors: [Continuation] = []
    package init() {}

    package func read(_ request: Query, from accounts: [AccountSnapshot]) throws -> Page {
        let account = try AccountSnapshot.select(request.accountID, from: accounts)
        let pageSize: Int
        switch request.operation {
        case .members, .contacts: pageSize = request.limit ?? 200
        case .chatSearch: pageSize = request.limit ?? 20
        default: pageSize = request.limit ?? 50
        }
        let count = request.maxMessages ?? pageSize
        guard (1...10_000).contains(count), (1...10_000).contains(pageSize),
              request.maxMessages == nil || request.operation == .history,
              request.from == nil || (request.operation == .history && request.cursor == nil) else {
            throw ReadFailure("invalid_arguments")
        }
        let query = request.query ?? ""
        if request.operation == .search || request.operation == .chatSearch {
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  query.utf8.count <= 4096 else { throw ReadFailure("invalid_arguments") }
        }

        var scope = request
        scope.cursor = nil
        scope.from = nil
        scope.accountID = account.accountID
        var offset = 0
        var anchor = request.from
        if let token = request.cursor {
            guard let saved = cursors.first(where: { $0.token == token }), saved.scope == scope else {
                throw ReadFailure("invalid_cursor")
            }
            guard saved.revision == account.revision, saved.zone == account.timeZone?.identifier else { throw ReadFailure("source_changed") }
            offset = saved.offset
            anchor = saved.anchor
        }

        var gaps = Set<String>()
        if account.origin == .background {
            gaps.insert("loaded_messages_only")
            if account.chats.contains(where: { $0.messages.first?.observationOnly == true }) {
                gaps.insert("observed_time")
            } else {
                gaps.insert("no_background_updates")
            }
        }
        var skipped = 0
        var coverage: [String: Date]?
        var items: [Item] = []
        var more = false
        func take<S: Sequence>(_ sequence: S, _ row: (S.Element) -> Item) {
            // Limit the extra materialization to a single page and one lookahead.
            for element in sequence.dropFirst(offset) {
                if items.count == count { more = true; break }
                items.append(row(element))
            }
        }
        func matches(_ text: String) -> Bool {
            text.range(of: query, options: [.literal, .caseInsensitive]) != nil
        }
        switch request.operation {
        case .chats, .chatSearch:
            guard Set(account.chats.map(\.chatID)).count == account.chats.count,
                  !account.chats.contains(where: { $0.chatID.isEmpty }) else {
                throw ReadFailure("identity_ambiguous")
            }
            let sorted = account.chats.sorted {
                let lhs = $0.messages.first?.sentAt ?? .distantPast
                let rhs = $1.messages.first?.sentAt ?? .distantPast
                return lhs == rhs ? $0.chatID < $1.chatID : lhs > rhs
            }
            if request.operation == .chats {
                take(sorted, Item.chat)
            } else {
                let hits = sorted.filter {
                    guard let title = $0.title else {
                        gaps.insert("title_unavailable")
                        skipped += 1
                        return false
                    }
                    return matches(title)
                }
                take(hits, Item.chat)
            }
        case .chat:
            items = [.chat(try account.chat(request.chatID))]
        case .me:
            guard let me = account.me else { throw ReadFailure("identity_unavailable") }
            items = [.person(me)]
        case .user:
            guard let id = request.userID, !id.isEmpty else { throw ReadFailure("invalid_arguments") }
            let found = account.profiles.filter { $0.userID == id }
            guard let person = found.first else { throw ReadFailure("user_not_found") }
            guard found.count == 1 else { throw ReadFailure("identity_ambiguous") }
            items = [.person(person)]
        case .members, .contacts:
            let people: [Person]
            if request.operation == .members {
                guard let members = try account.chat(request.chatID).members else {
                    throw ReadFailure("membership_unavailable")
                }
                people = members
            } else {
                guard let contacts = account.contacts else { throw ReadFailure("contacts_unavailable") }
                people = contacts
            }
            take(people, Item.person)
        case .history, .search:
            let chat = try account.chat(request.chatID)
            let range = try CalendarBounds(request.since, request.until, timeZone: account.timeZone)
            if let first = chat.messages.last, let last = chat.messages.first {
                coverage = ["first": first.sentAt, "last": last.sentAt]
            }
            if chat.senderUnavailable { gaps.insert("sender_unavailable") }
            skipped = chat.undecodable
            if skipped > 0 { gaps.insert("undecodable") }
            var start = chat.messages.startIndex
            if let anchor {
                guard let index = chat.messages.firstIndex(where: { $0.messageID == anchor }) else {
                    throw ReadFailure("message_not_found")
                }
                start = index + 1
            }
            var matching = 0
            for message in chat.messages[start...] where range.includes(message.sentAt) {
                if request.operation == .search {
                    if message.bodyMissing {
                        gaps.insert("body_not_cached")
                        skipped += 1
                    }
                    guard let text = message.text, matches(text) else { continue }
                }
                matching += 1
                guard matching > offset else { continue }
                if items.count == count {
                    more = true
                    // A search still counts all missing bodies in the requested range.
                    if request.operation == .history { break }
                    continue
                }
                if message.bodyMissing { gaps.insert("body_not_cached") }
                items.append(.message(message))
            }
        }
        var next: String?
        if more {
            let token = UUID().uuidString
            if cursors.count >= 128 { cursors.removeFirst() }
            cursors.append(Continuation(token: token, scope: scope, revision: account.revision, zone: account.timeZone?.identifier,
                                        anchor: anchor, offset: offset + items.count))
            next = token
        }
        return Page(accessPath: account.origin.path, source: account.origin.source,
                    accountID: account.accountID, chatID: request.chatID,
                    timezone: account.timeZone?.identifier, coverage: coverage,
                    partialReasons: gaps.sorted(), skippedCount: skipped, items: items, nextCursor: next)
    }
}
