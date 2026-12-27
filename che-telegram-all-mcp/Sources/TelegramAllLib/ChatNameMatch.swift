import Foundation

/// The names of a chat that `search_chats` compares; one that is not known is left out, not guessed.
struct ChatNames {
    let title: String?
    /// First and last name, only for a private or secret chat whose user is known.
    let person: (first: String, last: String)?
    /// Active usernames, without `@`.
    let usernames: [String]

    init(title: String?, person: (first: String, last: String)? = nil, usernames: [String] = []) {
        self.title = title
        self.person = person
        self.usernames = usernames
    }
}

/// Whether a chat matches a query by its names (capability telegram-chat-search;
/// PsychQuant/che-msg#100): without regard to spaces, to case, or to the order in which a person's
/// two names are typed. The one rule both modes use.
struct ChatNameMatch {
    private let query: String
    /// The query without one leading `@`; empty when nothing else is left, and then no username matches.
    private let username: String

    /// nil when the query holds nothing but whitespace: this rule does not decide such a query.
    init?(query: String) {
        let normalized = Self.normalized(query)
        guard !normalized.isEmpty else { return nil }
        self.query = normalized
        username = normalized.hasPrefix("@") ? String(normalized.dropFirst()) : normalized
    }

    func matches(_ names: ChatNames) -> Bool {
        let reversed = names.person.map { $0.last + $0.first }
        return [names.title, reversed].contains { $0.map { Self.contains($0, query) } ?? false }
            || names.usernames.contains { Self.contains($0, username) }
    }

    private static func contains(_ name: String, _ query: String) -> Bool {
        normalized(name).range(of: query, options: .caseInsensitive) != nil
    }

    /// By scalar: a space followed by a combining mark is one Character that is no whitespace.
    private static func normalized(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isWhitespace }))
    }
}

/// What `findChats` asks TDLib.
protocol ChatSearchSource: Sendable {
    associatedtype Found: Sendable
    /// TDLib's own `searchChats`.
    func tdlibSearch(query: String, limit: Int) async throws -> [Int64]
    /// The first `limit` chats of the main chat list or of the archive.
    func listedChatIds(archived: Bool, limit: Int) async throws -> [Int64]
    func searchedChat(id: Int64) async throws -> Found
    /// nil when the chat is neither private nor secret. When its user cannot be read, only the title.
    func personalNames(of chat: Found) async -> ChatNames?
}

/// How many chats of each list `findChats` compares itself. An estimate: enough for the chats an
/// account uses, and every one of them costs up to two requests to TDLib.
let knownChatSearchLimit = 500

/// How long `findChats` looks through the lists. An estimate as well: TDLib loads a list 100 chats at a
/// time, from Telegram when its database has no more, and without a connection it does not answer.
let knownChatSearchTime: Duration = .seconds(15)

/// The chats TDLib finds for `query`. When it finds none, the private and secret chats among the
/// first 500 of the main list and of the archive whose names match, main list first (#100): TDLib
/// does not find a name typed without its space. When the lists could not be read to the end,
/// `incomplete` is the reason and `chats` has what was found until then.
func findChats<Source: ChatSearchSource>(
    query: String, limit: Int, in source: Source, time: Duration = knownChatSearchTime
) async throws -> (chats: [Source.Found], incomplete: String?) {
    var found: [Source.Found] = []
    for id in try await source.tdlibSearch(query: query, limit: limit) {
        found.append(try await source.searchedChat(id: id))
    }
    guard found.isEmpty, let match = ChatNameMatch(query: query) else { return (found, nil) }
    // A stream, because a request TDLib does not answer cannot be cancelled either: the first of the
    // two tasks to end it ends the wait, and a request still open is left behind.
    let (stream, matches) = AsyncThrowingStream.makeStream(of: Source.Found.self)
    let search = Task {
        do {
            try await searchKnownChats(match, limit: limit, in: source) { matches.yield($0) }
            matches.finish()
        } catch {
            matches.finish(throwing: error)
        }
    }
    let timer = Task {
        try await Task.sleep(for: time)
        matches.finish(throwing: ChatSearchTimeout(time: time))
    }
    defer {
        search.cancel()
        timer.cancel()
    }
    do {
        for try await chat in stream { found.append(chat) }
        try Task.checkCancellation()
        return (found, nil)
    } catch {
        return (found, error.localizedDescription)
    }
}

/// Gives `found` the matching chats of both lists, at most `limit`, and asks for nothing after the last.
private func searchKnownChats<Source: ChatSearchSource>(
    _ match: ChatNameMatch, limit: Int, in source: Source, found: (Source.Found) -> Void
) async throws {
    var count = 0
    var seen: Set<Int64> = []
    for archived in [false, true] {
        for id in try await source.listedChatIds(archived: archived, limit: knownChatSearchLimit) where seen.insert(id).inserted {
            try Task.checkCancellation()
            let chat = try await source.searchedChat(id: id)
            guard let names = await source.personalNames(of: chat), match.matches(names) else { continue }
            found(chat)
            count += 1
            if count >= limit { return }
        }
    }
}

private struct ChatSearchTimeout: LocalizedError {
    let time: Duration
    var errorDescription: String? { "TDLib did not give the chat lists within \(time)" }
}

/// What `TDLibClient.searchChats` answers.
public struct ChatSearchAnswer {
    /// The chats found, as a JSON array.
    public let json: String
    /// Why the search is incomplete, so that chats can be missing; nil when it is not.
    public let incomplete: String?

    public init(json: String, incomplete: String?) {
        self.json = json
        self.incomplete = incomplete
    }
}
