import Foundation

/// A sent message's key while it is pending: its chat and the temporary id
/// TDLib returned when the message was created.
public struct SendKey: Hashable, Sendable {
    public let chatId: Int64
    public let messageId: Int64

    public init(chatId: Int64, messageId: Int64) {
        self.chatId = chatId
        self.messageId = messageId
    }
}

/// What became of one sent file.
public enum SendOutcome: Equatable, Sendable {
    case sent(messageId: Int64)
    case failed(code: Int, message: String)
    case deleted
    case unconfirmed

    /// A failure with TDLib's code and message. The message of code 406 must
    /// not be shown (TDLib's rule, applied by `tdlibCall` to refused requests),
    /// so it is dropped here too, for failures that arrive as updates or on a
    /// message TDLib returns already failed (#130).
    public static func failure(code: Int, message: String) -> SendOutcome {
        .failed(code: code, message: code == 406 ? "" : message)
    }
}

/// Reads send results from TDLib's raw update JSON (#116), using only the
/// fields it needs: a full `Update` decode also decodes the whole `Message`,
/// and an update whose message does not decode is dropped by the client's
/// update callback, so a result would be lost to an unrelated field.
public enum SendResultUpdate {
    private static let markers = ["\"updateMessageSend", "\"updateDeleteMessages\""].map { Data($0.utf8) }

    private struct Payload: Decodable {
        struct TDError: Decodable { let code: Int; let message: String }
        let type: String
        let oldMessageId: Int64?
        let message: MessageKeys?
        let error: TDError?
        let chatId: Int64?
        let messageIds: [Int64]?
        let fromCache: Bool?

        enum CodingKeys: String, CodingKey {
            case type = "@type", oldMessageId = "old_message_id", message, error
            case chatId = "chat_id", messageIds = "message_ids", fromCache = "from_cache"
        }
    }

    private struct MessageKeys: Decodable {
        let id: Int64
        let chatId: Int64
        enum CodingKeys: String, CodingKey { case id, chatId = "chat_id" }
    }

    /// The send results `data` carries: one for `updateMessageSendSucceeded`
    /// and `updateMessageSendFailed`, one per id for `updateDeleteMessages`
    /// whose `from_cache` is false, none for anything else.
    public static func read(_ data: Data) -> [(key: SendKey, outcome: SendOutcome)] {
        guard markers.contains(where: { data.range(of: $0) != nil }),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else { return [] }
        switch payload.type {
        case "updateMessageSendSucceeded":
            guard let old = payload.oldMessageId, let message = payload.message else { return [] }
            return [(SendKey(chatId: message.chatId, messageId: old), .sent(messageId: message.id))]
        case "updateMessageSendFailed":
            guard let old = payload.oldMessageId, let message = payload.message else { return [] }
            let error = payload.error
            return [(SendKey(chatId: message.chatId, messageId: old),
                     .failure(code: error?.code ?? 0, message: error?.message ?? "send failed"))]
        case "updateDeleteMessages":
            guard payload.fromCache == false, let chat = payload.chatId else { return [] }
            return (payload.messageIds ?? []).map { (SendKey(chatId: chat, messageId: $0), .deleted) }
        default:
            return []
        }
    }
}

/// Waits for the send results of a call's files (#116). A result that
/// arrives before anyone waits for its key is kept, and dropped once an hour
/// has passed unclaimed (results of `send_message` and of other clients'
/// messages are recorded too). A key without a result when the timeout
/// passes is `unconfirmed`; nothing is cancelled.
public actor SendResultWaiter {
    public static let unclaimedLifetime: TimeInterval = 3600

    private let now: @Sendable () -> Date
    private var stored: [SendKey: (outcome: SendOutcome, at: Date)] = [:]
    private var pending: [SendKey: CheckedContinuation<SendOutcome, Never>] = [:]
    private var expired: Set<SendKey> = []

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// Records `outcome` for `key`: it ends a wait for `key`, or is kept.
    public func record(_ outcome: SendOutcome, for key: SendKey) {
        if let continuation = pending.removeValue(forKey: key) {
            continuation.resume(returning: outcome)
            return
        }
        let cutoff = now().addingTimeInterval(-Self.unclaimedLifetime)
        stored = stored.filter { $0.value.at >= cutoff }
        stored[key] = (outcome, now())
    }

    /// The outcome of every key in `keys`, waiting at most `timeout` in all.
    public func results(for keys: [SendKey], timeout: Duration) async -> [SendKey: SendOutcome] {
        let timer = Task { [keys] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self.expire(keys)
        }
        defer { timer.cancel() }
        var results: [SendKey: SendOutcome] = [:]
        for key in keys {
            results[key] = await outcome(for: key)
        }
        expired.subtract(keys)
        return results
    }

    private func outcome(for key: SendKey) async -> SendOutcome {
        if let stored = stored.removeValue(forKey: key) { return stored.outcome }
        if expired.contains(key) { return .unconfirmed }
        return await withCheckedContinuation { pending[key] = $0 }
    }

    private func expire(_ keys: [SendKey]) {
        for key in keys {
            if let continuation = pending.removeValue(forKey: key) {
                continuation.resume(returning: .unconfirmed)
            } else if stored[key] == nil {
                expired.insert(key)
            }
        }
    }

    var unclaimedCount: Int { stored.count }
}
