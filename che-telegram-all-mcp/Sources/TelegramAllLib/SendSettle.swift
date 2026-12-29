import Foundation
@preconcurrency import TDLibKit

/// Where a message stood when TDLib returned it: sent (no sending state),
/// still being sent (its result comes later as an update), or already failed.
public enum SendState: Equatable, Sendable {
    case sent
    case pending
    case failed(code: Int, message: String)

    public init(_ state: MessageSendingState?) {
        switch state {
        case .none: self = .sent
        case .messageSendingStatePending: self = .pending
        case .messageSendingStateFailed(let failed): self = .failed(code: failed.error.code, message: failed.error.message)
        }
    }

    /// The `sending_state` of a message object (#181): nil once the message is sent.
    public var label: String? {
        switch self {
        case .sent: return nil
        case .pending: return Self.pendingLabel
        case .failed: return Self.failedLabel
        }
    }

    static let pendingLabel = "pending"
    static let failedLabel = "failed"
}

extension ResendableMessage {
    init?(_ message: Message) {
        guard case .messageSendingStateFailed(let failed)? = message.sendingState else { return nil }
        self.init(messageId: message.id, canRetry: failed.canRetry, retryAfter: failed.retryAfter)
    }
}

/// A text message that did not reach Telegram for a reason other than a TDLib
/// error (#130).
public enum SendResultError: LocalizedError, Equatable {
    case deletedBeforeSent

    public var errorDescription: String? {
        switch self {
        case .deletedBeforeSent:
            return "The message was deleted before it was sent; it did not reach the chat."
        }
    }
}

/// The send-result step shared by text, forwarded and file messages (#130):
/// a message is answered only once its result is known or the wait is over.
public enum SendSettle {
    /// The note on a message without a result when the wait is over.
    public static let unconfirmedNote = "The result did not arrive in time: the message may already have been sent, "
        + "and its id will change once it is. Check the chat before sending again or editing it."

    /// The outcome of each of `messages` (in order): a sent or failed message
    /// at once, a pending one from `waiter`, all pending ones within
    /// `timeout` in all. Nothing is cancelled when the wait is over, also when
    /// it is because the call was cancelled.
    public static func settle(
        messages: [(key: SendKey, state: SendState)],
        waiter: SendResultWaiter,
        timeout: Duration
    ) async -> [SendOutcome] {
        var outcomes: [SendOutcome?] = messages.map { message in
            switch message.state {
            case .sent: return .sent(messageId: message.key.messageId)
            case .failed(let code, let text): return .failure(code: code, message: text)
            case .pending: return nil
            }
        }
        let waiting = messages.indices.filter { outcomes[$0] == nil }
        guard !waiting.isEmpty else { return outcomes.map { $0 ?? .unconfirmed } }
        let keys = waiting.map { messages[$0].key }
        let results = await waiter.results(for: keys, timeout: timeout, endsWhenCancelled: true)
        for (index, key) in zip(waiting, keys) { outcomes[index] = results[key] ?? .unconfirmed }
        return outcomes.map { $0 ?? .unconfirmed }
    }

    /// The answer of a text message from the object built when TDLib created
    /// it: sent → the new id and `status` "sent"; unconfirmed → the temporary
    /// id, `status` "unconfirmed" and `note`; failed → TDLib's error is thrown;
    /// deleted → `SendResultError.deletedBeforeSent` is thrown.
    public static func respond(_ message: [String: Any], outcome: SendOutcome) throws -> [String: Any] {
        var answer = message
        answer["sending_state"] = nil   // as TDLib created it; `status` tells the result
        switch outcome {
        case .sent(let id):
            answer["id"] = id
            answer["status"] = "sent"
        case .unconfirmed:
            answer["status"] = "unconfirmed"
            answer["note"] = unconfirmedNote
        case .failed(let code, let text):
            throw TDLibClient.TDError.tdlibError(code: code, message: text)
        case .deleted:
            throw SendResultError.deletedBeforeSent
        }
        return answer
    }
}
