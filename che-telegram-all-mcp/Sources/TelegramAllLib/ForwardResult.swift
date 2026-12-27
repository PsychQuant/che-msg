import Foundation
@preconcurrency import TDLibKit

/// TDLib's answer to `forwardMessages`, read per message (PsychQuant/che-msg#130).
///
/// TDLib answers `null` for a message it could not forward; TDLibKit types the list as
/// `[Message]`, so one `null` made the whole answer fail to decode although the other
/// messages had been forwarded. Each item is read from the few fields its result needs
/// (id, chat id, sending state), the way `SendResultUpdate` reads updates, and the full
/// `Message` is decoded beside them for the answer's fields, so a message whose other
/// fields do not decode still has a result.
///
/// The requirement names the departures from TDLib's format that count as unreadable. For
/// others, which TDLib is not known to give, it promises only one entry per message, in
/// order, so no check is added for them here (decided 2026-12-24, after four review rounds).
public enum ForwardResult {
    /// What TDLib's answer says about one message. `FileSends` reads the answer to
    /// `resendMessages`, which has the same form, with it too (#181).
    enum Item {
        /// TDLib answered `null`: the message could not be forwarded.
        case notForwarded
        /// The answer does not tell; the message may have been forwarded.
        case unreadable
        /// The forwarded message; `message` is nil when its other fields do not decode.
        case forwarded(key: SendKey, state: SendState, message: Message?)
    }

    private struct Keys: Decodable {
        struct TDError: Decodable {
            let type: String?
            let code: Int
            let message: String
            enum CodingKeys: String, CodingKey { case type = "@type", code, message }
        }
        /// Read by its type first: only a failed state has an error to read, and without
        /// TDLib's error it does not decode. Any other state is waited for.
        struct State: Decodable {
            let state: SendState
            enum CodingKeys: String, CodingKey { case type = "@type", error }

            init(from decoder: Decoder) throws {
                guard let keys = try? decoder.container(keyedBy: CodingKeys.self),
                      let type = try? keys.decode(String.self, forKey: .type), type == "messageSendingStateFailed" else {
                    state = .pending
                    return
                }
                let error = try keys.decode(TDError.self, forKey: .error)
                guard error.type ?? "error" == "error" else {
                    throw DecodingError.dataCorruptedError(forKey: .error, in: keys, debugDescription: "not an error object")
                }
                state = .failed(code: error.code, message: error.message)
            }
        }
        let type: String?
        let id: Int64
        let chatId: Int64
        let sendingState: State?
        enum CodingKeys: String, CodingKey { case type = "@type", id, chatId = "chat_id", sendingState = "sending_state" }
    }

    /// The error of a message TDLib could not forward (it answered `null`).
    public static let notForwardedMessage = "TDLib could not forward this message"

    /// The note on a message for which TDLib's answer could not be read.
    public static let unreadableNote = "TDLib accepted the forward, but its answer for this message could not be read; "
        + "the message may have been forwarded. Check the chat before forwarding again."

    /// The entries of `forward_messages`: one per id in `sourceIds`, in order, each with
    /// `source_message_id` and `status`, from TDLib's `answer` to an accepted request and
    /// the send results `waiter` has within `timeout` in all. A sent entry carries the
    /// message's fields (`fields`) with the new id, one without a result in time the
    /// temporary id and a note. Only `null` counts as a message TDLib could not forward;
    /// an item that cannot be read is unconfirmed, because it may have been forwarded.
    public static func report(answer: Data, sourceIds: [Int64], waiter: SendResultWaiter, timeout: Duration,
                              fields: (Message) -> [String: Any]) async -> [[String: Any]] {
        let items = read(answer, count: sourceIds.count)
        let forwarded = items.compactMap { item -> (key: SendKey, state: SendState)? in
            guard case .forwarded(let key, let state, _) = item else { return nil }
            return (key, state)
        }
        var outcomes = await SendSettle.settle(messages: forwarded, waiter: waiter, timeout: timeout).makeIterator()
        return zip(sourceIds, items).map { sourceId, item in
            var entry: [String: Any]
            switch item {
            case .notForwarded:
                entry = ["status": "failed", "error": ["code": 0, "message": notForwardedMessage] as [String: Any]]
            case .unreadable:
                entry = ["status": "unconfirmed", "note": unreadableNote]
            case .forwarded(let key, _, let message):
                entry = self.entry(outcomes.next() ?? .unconfirmed, temporaryId: key.messageId, fields: message.map(fields) ?? [:])
            }
            entry["source_message_id"] = sourceId
            return entry
        }
    }

    /// One item per message asked for. An object is read only when its type is the expected
    /// one (an item or error without a type counts as a message or an error). Items are
    /// matched to messages by position, so a missing list, or one of another length, tells
    /// nothing about any of them.
    static func read(_ answer: Data, count: Int) -> [Item] {
        guard let object = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              object["@type"] as? String == "messages",
              let list = object["messages"] as? [Any], list.count == count else {
            return [Item](repeating: .unreadable, count: count)
        }
        let decoder = makeUpdateDecoder()
        return list.map { item in
            if item is NSNull { return .notForwarded }
            // An item that is not an object or array is refused with an error (#102).
            guard let data = try? JSONOutput.data(item),
                  let keys = try? JSONDecoder().decode(Keys.self, from: data),
                  keys.type ?? "message" == "message" else { return .unreadable }
            return .forwarded(key: SendKey(chatId: keys.chatId, messageId: keys.id), state: keys.sendingState?.state ?? .sent,
                              message: try? decoder.decode(Message.self, from: data))
        }
    }

    static func entry(_ outcome: SendOutcome, temporaryId: Int64, fields: [String: Any]) -> [String: Any] {
        switch outcome {
        case .sent(let id):
            var entry = fields.merging(["id": id, "status": "sent"]) { $1 }
            entry["sending_state"] = nil   // as TDLib created it; `status` tells the result
            return entry
        case .failed(let code, let message):
            return ["status": "failed", "error": ["code": code, "message": message] as [String: Any]]
        case .deleted:
            return ["status": "deleted"]
        case .unconfirmed:
            return ["status": "unconfirmed", "id": temporaryId, "note": SendSettle.unconfirmedNote]
        }
    }
}
