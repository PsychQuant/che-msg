import Foundation
import SlackWebLib

/// User names for one tool call: each user is looked up once, and at most
/// `limit` distinct users are looked up. `list_conversations` uses it for
/// direct-message names; `archive_conversation_to_markdown` for senders and
/// mentions, without a limit here (`ArchiveRequestBudget` ends the lookup
/// of mentions).
///
/// A lookup that Slack answers with an ordinary error (`slackError`, such as
/// `user_not_found` for a user outside the workspace) names only that
/// entry. Any other failure (session, rate limit, Enterprise Grid, network,
/// cancellation) is thrown, since it would fail every later lookup too.
struct DirectMessageNames {
    struct Name: Equatable {
        let value: String?
        let error: String?
    }

    let limit: Int
    private var cache: [String: Name] = [:]

    init(limit: Int) { self.limit = limit }

    /// Whether `user` was looked up already, so asking again costs nothing.
    func isKnown(_ user: String) -> Bool { cache[user] != nil }

    /// What `user` is called, once looked up; nil before, and for a user
    /// without a name.
    func knownName(of user: String) -> String? { cache[user]?.value }

    mutating func name(of user: String, lookup: () async throws -> SlackUser) async throws -> Name {
        if let known = cache[user] { return known }
        guard cache.count < limit else { return Name(value: nil, error: "lookup_limit") }
        let name: Name
        do {
            name = try await lookup().preferredName.map { Name(value: $0, error: nil) } ?? Name(value: nil, error: "no_name")
        } catch SlackError.slackError(let code) {
            name = Name(value: nil, error: code)
        }
        cache[user] = name
        return name
    }
}
