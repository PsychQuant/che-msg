import Foundation

/// The one place the package writes JSON (PsychQuant/che-msg#147).
///
/// `JSONSerialization.data(withJSONObject:)` raises an Objective-C exception for a value JSON
/// cannot hold (NaN, infinity, a `Date`). Swift's `try` and `catch` do not see it, so the process
/// would end; the value is checked first and refused with a `TelegramError` instead.
public enum TelegramJSON {
    /// The body of the request `method`; throws `requestNotJSON`.
    static func requestBody(_ params: [String: Any], method: String) throws -> Data {
        try data(params, options: [], notJSON: .requestNotJSON(method: method))
    }

    /// An answer of the Bot API as indented text with sorted keys, as the MCP tools and the
    /// `telegram-bot` command show it; throws `answerNotJSON`.
    public static func answerText(_ answer: [String: Any]) throws -> String {
        String(decoding: try data(answer, options: [.prettyPrinted, .sortedKeys], notJSON: .answerNotJSON), as: UTF8.self)
    }

    private static func data(_ object: [String: Any], options: JSONSerialization.WritingOptions,
                             notJSON error: TelegramError) throws -> Data {
        // The writer itself throws for what the check lets pass: a key that is not valid Unicode.
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: options) else { throw error }
        return data
    }
}
