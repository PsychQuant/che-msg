import Foundation
@preconcurrency import TelegramAllLib

// What the chat cache adds to `search_chats` and `get_chat_history` (telegram-chat-cache,
// PsychQuant/che-msg#100), for TDLib mode and the local cache alike: aliases, the last-read mark, and the
// cache note. The note is a text item of its own, after the sync or local-cache note and before the message
// notice, which so covers the titles it repeats; its first line is `cache: ` and the facts that apply.

// MARK: - Aliases

/// Answers `search_chats` from the live search, `found`. The only chat found is recorded under the query, in
/// passing, and under `rememberAs`; when nothing was found, the chat an alias names is read by its id. `doubt`
/// is why the search may have missed chats, if it may. `account` is asked for only when the cache is needed.
/// `readChat` gives a JSON array, empty when it has no such chat.
internal func searchWithAliases(
    _ found: ChatSearchAnswer, doubt: String? = nil, query: String, limit: Int, rememberAs: String?,
    account: () async -> AccountCache?, readChat: (_ chatId: Int64) async throws -> String
) async -> (json: String, note: String?) {
    let chats = foundChats(found.json), key = AliasKey.of(query)
    let obstacle = obstacleToRecording(chats, found, doubt: doubt, query: query, limit: limit)
    let cache = chats.count > 1 || key.isEmpty ? nil : await account()
    var json = found.json, facts: [String] = [], lines: [String] = []

    // Why `rememberAs` was not recorded, or nil and the alias of another chat it replaced.
    var refusal = obstacle.map { ": \($0)" }, replaced: AliasRecord?
    if obstacle == nil {
        let change = cache?.recordAliases([query], rememberAs: rememberAs, chatId: chats[0].id, title: chats[0].title)
            ?? CacheRead(nil, .accountUnknown)
        refusal = change.unavailable.map { " \($0.explained)" }
        replaced = change.value
    }
    if let alias = cache?.alias(forKey: key).value {
        if let chat = chats.first {
            if alias.chatId != chat.id {
                facts.append("conflicting-alias")
                lines.append("alias \(quoted(alias.text)) (\(alias.remembered ? "kept with remember_as" : "recorded by an earlier search")) "
                    + "still names chat \(alias.chatId), not chat \(chat.id) found now; remember_as with this name moves it")
            }
        } else {
            let named = await answer(from: alias, readChat: readChat)
            json = named.json
            facts.append("alias")
            lines += named.lines
        }
    }
    if let rememberAs {
        facts.append(refusal == nil ? "remembered" : "not-remembered")
        lines.append("alias \(quoted(rememberAs)) " + (refusal.map { "was not recorded\($0)" }
            ?? "-> chat \(chats[0].id)" + (replaced.map { "; it named chat \($0.chatId) before" } ?? "")))
    }
    return (json, facts.isEmpty ? nil : cacheNote(facts, lines))
}

/// Why the live search does not show that exactly one chat has the name; nil when it does.
private func obstacleToRecording(_ chats: [FoundChat], _ found: ChatSearchAnswer, doubt: String?, query: String, limit: Int) -> String? {
    if chats.isEmpty { return "the search found no chat" }
    if chats.count > 1 { return "the search found \(chats.count) chats" }
    if limit == 1 { return "with `limit` 1 the search cannot tell whether other chats match" }
    if found.incomplete != nil { return "the search was incomplete, so other chats may match" }
    if let doubt { return "\(doubt), so other chats may match" }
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
    return try LastReadCall(history: history, chatId: args.chatId, cap: cap, allowGap: args.allowGap, account: await account())
}

/// One `get_chat_history` call with `since_last_read`: the messages it returns, and once they are written
/// the way the call asked for, the chat's new mark. The mark moves in `finish`, so that a call that fails
/// before leaves the messages unread. That is what the server returns, not what the client receives: when the
/// connection ends in between, the messages count as read.
internal struct LastReadCall {
    /// The messages after the mark, as the objects they were read as.
    let json: String
    private let chatId: Int64
    private let cap: Int
    private let allowGap: Bool
    private let account: AccountCache?
    private let before: CacheRead<Int64?>
    private let window: LastReadWindow

    /// Without a mark that can be read, the messages are the newest ones up to `cap`.
    init(history: String, chatId: Int64, cap: Int, allowGap: Bool = false, account: AccountCache?) throws {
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
        self.allowGap = allowGap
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
        let (mark, held) = window.outcome(answeredBy: source, allowGap: allowGap)
        return note([limit, count + (before.value == nil ? "" : " newer than the mark"), change(to: mark, held: held)])
    }

    private func change(to mark: Int64?, held: LastReadWindow.Held?) -> String {
        let still = before.value.map { "mark still \($0)" } ?? "still no mark"
        if let held { return "\(still) (\(held.rawValue)): \(explanation(of: held))" }
        guard let newest = mark, newest != before.value, let account else { return still }
        let covered = window.coveredAfter
        let change = account.advanceLastReadMark(chatId: chatId, to: newest, after: allowGap ? .min : covered)
        guard let move = change.value, let now = move.now else { return "\(still) \((change.unavailable ?? .unwritable).explained)" }
        if now > newest { return "mark now \(now), moved there by another call" }
        if now < newest {
            return "mark now \(now) (incomplete): another call moved it there meanwhile, and messages between it and the "
                + "returned ones were left out; call again to get them"
        }
        guard let left = move.before, left < covered, let oldest = window.returned.min() else { return "mark now \(now)" }
        return "mark now \(now) (allow_gap): messages after \(left) and before \(oldest) were not returned; "
            + "read them with from_message_id \(oldest)"
    }

    private func explanation(of held: LastReadWindow.Held) -> String {
        switch held {
        case .incomplete:
            return "more messages are newer than the mark than the \(cap) asked for, and only the newest were returned; "
                + (cap < LastReadWindow.largestRead ? "call again with a larger max_messages to get them all"
                    : "one call reads no more, so call again with allow_gap true to move the mark past the older ones, and read those "
                        + "with from_message_id")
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
        case .unsafePath: "a symbolic link, something another user owns, a file with a second name, or access entries that "
            + "cannot be removed are in the path of the cache"
        case .unwritable: "a cache directory or file cannot be created, read or replaced"
        case .corrupt: "a cache file does not have the expected content"
        case .unsupportedVersion: "a newer version of this server wrote the cache file"
        case .busy: "another process held the lock of the cache for too long"
        }
        return "(\(rawValue)): \(meaning)"
    }
}
