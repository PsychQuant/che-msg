import Foundation
@preconcurrency import TelegramAllLib

// What the chat cache adds to `search_chats` and `get_chat_history` (telegram-chat-cache,
// PsychQuant/che-msg#100), for TDLib mode and the local cache alike: aliases, the last-read mark, and the
// cache note. The note is a text item of its own, after the sync or local-cache note and before the message
// notice, which so covers the titles it repeats; its first line is `cache: ` and the facts that apply.

// MARK: - Aliases

/// Answers `search_chats` from the live search, `found`. The only chat found is recorded under the query
/// and under `rememberAs`; when nothing was found, the chat an alias names is read by its id. `account` is
/// asked for only when the cache is needed. `readChat` gives a JSON array, empty when it has no such chat.
internal func searchWithAliases(
    _ found: ChatSearchAnswer, query: String, limit: Int, rememberAs: String?,
    account: () async -> AccountCache?, readChat: (_ chatId: Int64) async throws -> String
) async -> (json: String, note: String?) {
    let chats = foundChats(found.json)
    if let obstacle = obstacleToRecording(chats, found, query: query, limit: limit) {
        let refusal = rememberAs.map { "alias \(quoted($0)) was not recorded: \(obstacle)" }
        guard chats.isEmpty, !AliasKey.of(query).isEmpty, let cache = await account(),
              let alias = cache.alias(forKey: AliasKey.of(query)).value else {
            return (found.json, refusal.map { cacheNote(["not-remembered"], [$0]) })
        }
        let named = await answer(from: alias, readChat: readChat)
        return (named.json, cacheNote(["alias"] + (refusal == nil ? [] : ["not-remembered"]), named.lines + [refusal].compactMap { $0 }))
    }
    let unavailable = await account().map {
        $0.recordAliases([query, rememberAs].compactMap { $0 }, chatId: chats[0].id, title: chats[0].title)
    } ?? .accountUnknown
    // The query is recorded in passing: only a name the caller asked to keep is reported.
    guard let rememberAs else { return (found.json, nil) }
    if let unavailable {
        return (found.json, cacheNote(["not-remembered"], ["alias \(quoted(rememberAs)) was not recorded \(unavailable.explained)"]))
    }
    return (found.json, cacheNote(["remembered"], ["alias \(quoted(rememberAs)) -> chat \(chats[0].id)"]))
}

/// Why the live search does not show that exactly one chat has the name; nil when it does.
private func obstacleToRecording(_ chats: [FoundChat], _ found: ChatSearchAnswer, query: String, limit: Int) -> String? {
    if chats.isEmpty { return "the search found no chat" }
    if chats.count > 1 { return "the search found \(chats.count) chats" }
    if limit == 1 { return "with `limit` 1 the search cannot tell whether other chats match" }
    if found.incomplete != nil { return "the search was incomplete, so other chats may match" }
    if AliasKey.of(query).isEmpty { return "a blank query lists chats, it does not look for one" }
    return nil
}

private func answer(from alias: AliasRecord, readChat: (Int64) async throws -> String) async -> (json: String, lines: [String]) {
    let recorded = "alias \(quoted(alias.text)) -> chat \(alias.chatId), recorded \(oneLine(alias.recordedAt))"
    guard let json = try? await readChat(alias.chatId), let chat = foundChats(json).first else {
        return ("[]", [recorded, "chat \(alias.chatId) could not be read"])
    }
    let changed = if let title = alias.title, let now = chat.title { title == now ? "no" : "yes" } else { "unknown" }
    return (json, [recorded, "recorded title: \(alias.title.map { oneLine($0) } ?? "(none)")", "title changed: \(changed)"])
}

private struct FoundChat {
    let id: Int64
    let title: String?
}

private func foundChats(_ json: String) -> [FoundChat] {
    let objects = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [[String: Any]] ?? []
    return objects.compactMap { object in
        (object["id"] as? NSNumber).map { FoundChat(id: $0.int64Value, title: object["title"] as? String) }
    }
}

// MARK: - The last-read mark

/// The call's part in the chat's last-read mark, or nil without `since_last_read`; `history` is what was
/// read with `args.maxMessages`.
internal func lastReadCall(_ history: String, _ args: GetChatHistoryArgs,
                           account: () async -> AccountCache?) async throws -> LastReadCall? {
    guard let cap = args.lastReadCap else { return nil }
    return try LastReadCall(history: history, chatId: args.chatId, cap: cap, account: await account())
}

/// One `get_chat_history` call with `since_last_read`: the messages it returns, and once they are written
/// the way the call asked for, the chat's new mark. The mark moves in `finish`, so that a call that fails
/// before leaves the messages unread.
internal struct LastReadCall {
    /// The messages after the mark, as the objects they were read as.
    let json: String
    private let chatId: Int64
    private let cap: Int
    private let account: AccountCache?
    private let before: CacheRead<Int64?>
    private let window: LastReadWindow

    /// Without a mark that can be read, the messages are the newest ones up to `cap`.
    init(history: String, chatId: Int64, cap: Int, account: AccountCache?) throws {
        guard let messages = try? JSONSerialization.jsonObject(with: Data(history.utf8)) as? [[String: Any]] else {
            throw UnreadableMessagesError()
        }
        let ids = try messages.map { message in
            guard let id = message["id"] as? NSNumber else { throw UnreadableMessagesError() }
            return id.int64Value
        }
        before = account?.lastReadMark(chatId: chatId) ?? CacheRead(nil, .accountUnknown)
        window = LastReadWindow(fetched: ids, mark: before.value, cap: cap)
        let returned = Set(window.returned)
        json = String(decoding: try JSONOutput.data(zip(ids, messages).filter { returned.contains($0.0) }.map(\.1)), as: UTF8.self)
        self.chatId = chatId
        self.cap = cap
        self.account = account
    }

    /// Moves the mark, if it may move, and returns the cache note.
    func finish(answeredBy source: LastReadWindow.Source) -> String {
        let count = "returned \(window.returned.count) messages"
        // A corrupt file holds no mark any more and is replaced. For every other reason a mark may still be
        // there, and messages above it that this call left out: moving it would hide them for good.
        if let reason = before.unavailable, reason != .corrupt {
            return note(["last-read limit not applied \(reason.explained)", count, "the mark was not changed"])
        }
        let limit = before.unavailable.map { "last-read limit not applied \($0.explained)" }
            ?? "last-read mark before this call: \(before.value.map { "\($0)" } ?? "none")"
        let (mark, held) = window.outcome(answeredBy: source)
        return note([limit, count + (before.value == nil ? "" : " newer than the mark"), change(to: mark, held: held)])
    }

    private func change(to mark: Int64?, held: LastReadWindow.Held?) -> String {
        let still = before.value.map { "mark still \($0)" } ?? "still no mark"
        if let held { return "\(still) (\(held.rawValue)): \(explanation(of: held))" }
        guard let mark, mark != before.value else { return still }
        if let unavailable = account?.advanceLastReadMark(chatId: chatId, to: mark) { return "\(still) \(unavailable.explained)" }
        return "mark now \(mark)"
    }

    private func explanation(of held: LastReadWindow.Held) -> String {
        switch held {
        case .incomplete where cap < LastReadWindow.largestRead:
            return "more messages are newer than the mark than the \(cap) asked for, and only the newest were returned; "
                + "call again with a larger max_messages to get them all"
        case .incomplete:
            return "one call reads at most \(cap) messages, and older ones can be newer than the mark; "
                + "read them with from_message_id or since_date"
        case .localCache:
            return "another process holds TDLib, and its local cache can lack messages; the same messages are returned again next time"
        case .notSynced:
            return "TDLib was not synced with Telegram, so messages can be missing; the same messages are returned again next time"
        }
    }

    private func note(_ lines: [String]) -> String { cacheNote(["last-read"], ["chat \(chatId): \(lines[0])"] + lines.dropFirst()) }
}

/// Not an empty answer: that would say there is nothing new.
private struct UnreadableMessagesError: LocalizedError {
    var errorDescription: String? { "the history could not be read as a list of messages, so since_last_read cannot be applied" }
}

// MARK: - The note

private func cacheNote(_ facts: [String], _ lines: [String]) -> String {
    (["cache: " + facts.joined(separator: ", ")] + lines).joined(separator: "\n")
}

/// A name people chose, in quotes and on one line, so that it cannot look like another line of the note.
private func quoted(_ name: String) -> String { "\"\(oneLine(name))\"" }

private extension CacheUnavailable {
    /// `(unwritable): a cache directory or file cannot be created, read or replaced`
    var explained: String {
        let meaning = switch self {
        case .accountUnknown: "the logged-in account could not be determined"
        case .unsafePath: "a symbolic link, or something another user owns, is in the path of the cache"
        case .unwritable: "a cache directory or file cannot be created, read or replaced"
        case .corrupt: "a cache file does not have the expected content"
        case .unsupportedVersion: "a newer version of this server wrote the cache file"
        case .busy: "another process held the lock of the cache for too long"
        }
        return "(\(rawValue)): \(meaning)"
    }
}
