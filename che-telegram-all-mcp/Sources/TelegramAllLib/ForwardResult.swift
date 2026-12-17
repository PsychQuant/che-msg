import Foundation
import TDLibKit

/// TDLib's answer to `forwardMessages`, read per message (PsychQuant/che-msg#130).
///
/// TDLib answers `null` for a message it could not forward; TDLibKit types the list as
/// `[Message]`, so one `null` made the whole answer fail to decode although the other
/// messages had been forwarded. Each entry is read from the few fields its result needs
/// (id, chat id, sending state), the way `SendResultUpdate` reads updates, and the full
/// `Message` is decoded beside them for the answer's fields, so a message whose other
/// fields do not decode still has a result.
public enum ForwardResult {
    /// One forwarded message as TDLib returned it.
    public struct Forwarded {
        public let id: Int64
        public let state: SendState
        /// Nil when the message's other fields do not decode.
        public let message: Message?
    }

    /// Thrown when the answer has no message list at all.
    public struct Unreadable: LocalizedError {
        public var errorDescription: String? {
            "TDLib accepted the forward, but its answer could not be read; some messages may have been forwarded. "
                + "Check the chat before forwarding again."
        }
    }

    private struct Keys: Decodable {
        struct TDError: Decodable { let code: Int; let message: String }
        struct State: Decodable {
            let type: String
            let error: TDError?
            enum CodingKeys: String, CodingKey { case type = "@type", error }
        }
        let id: Int64
        let chatId: Int64
        let sendingState: State?
        enum CodingKeys: String, CodingKey { case id, chatId = "chat_id", sendingState = "sending_state" }
    }

    /// One entry per message TDLib was asked to forward, in its order; nil where TDLib
    /// answered `null` (the message could not be forwarded).
    public static func read(_ answer: Data) throws -> [Forwarded?] {
        guard let object = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let list = object["messages"] as? [Any] else { throw Unreadable() }
        let decoder = makeUpdateDecoder()
        return list.map { item -> Forwarded? in
            guard !(item is NSNull),
                  let data = try? JSONSerialization.data(withJSONObject: item),
                  let keys = try? JSONDecoder().decode(Keys.self, from: data) else { return nil }
            let state: SendState
            switch keys.sendingState?.type {
            case nil: state = .sent
            case "messageSendingStateFailed":
                state = .failed(code: keys.sendingState?.error?.code ?? 0, message: keys.sendingState?.error?.message ?? "send failed")
            default: state = .pending
            }
            return Forwarded(id: keys.id, state: state, message: try? decoder.decode(Message.self, from: data))
        }
    }
}
