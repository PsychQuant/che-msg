import Foundation

/// The one place the package writes JSON with `JSONSerialization` (PsychQuant/che-msg#102).
/// `JSONEncoder`, which `SendReport` and `PendingRequestTransport` use, throws Swift errors.
///
/// `JSONSerialization.data(withJSONObject:)` raises an Objective-C exception for a value JSON
/// cannot hold (NaN, infinity, a `Date`). Swift's `try` and `catch` do not see it, so the process
/// would end; the value is checked first and refused with a Swift error instead. `TelegramJSON`
/// does the same for the bot (#147).
public enum JSONOutput {
    public enum Refusal: LocalizedError, Equatable {
        /// The value cannot be written as JSON.
        case answer
        /// The same, for the answer of a call that has already changed something on Telegram:
        /// a caller told only that the answer failed would send the message a second time.
        case answerAfterChange

        public var errorDescription: String? {
            switch self {
            case .answer:
                return "The answer has a value JSON cannot hold (a number that is not finite, or an unsupported type) "
                    + "and cannot be shown."
            case .answerAfterChange:
                return "TDLib carried out the call, but its answer has a value JSON cannot hold and cannot be shown. "
                    + "Repeating the call repeats its effect."
            }
        }
    }

    /// `value` as JSON; throws `Refusal.answer` when JSON cannot hold it.
    public static func data(_ value: Any, options: JSONSerialization.WritingOptions = [.sortedKeys]) throws -> Data {
        // The writer itself throws for what the check lets pass: a key that is not valid Unicode.
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: options) else { throw Refusal.answer }
        return data
    }

    /// The text of an answer, shared by `TDLibClient.toJSON` and `LocalTDLibReader.json`, so the
    /// two cannot drift apart. Compact with sorted keys: no line breaks, indentation or spaces
    /// around colons, which only cost tokens (#101).
    static func string(_ value: Any, afterChange: Bool = false) throws -> String {
        guard let data = try? data(value) else { throw afterChange ? Refusal.answerAfterChange : .answer }
        return String(decoding: data, as: UTF8.self)
    }
}
