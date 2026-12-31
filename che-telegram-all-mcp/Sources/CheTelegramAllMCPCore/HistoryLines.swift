import Foundation
@preconcurrency import TelegramAllLib

// `get_chat_history` with `format: "lines"` (PsychQuant/che-msg#100): the message JSON that TDLib mode
// and the local cache answer with, rewritten as one short line per message. The JSON itself stays as it
// is, because the exporter, the archive and the command line parse it.

/// The first content item of `get_chat_history`: `json` as it is, or as lines when `args` ask for them.
/// `senderContext` is asked only then, and only when there are messages, for the senders the lines may
/// name: each once, those of outgoing messages left out.
internal func historyAnswer(
    _ json: String, _ args: GetChatHistoryArgs,
    senderContext: (_ userIds: [Int64], _ chatIds: [Int64]) async throws -> SenderContext
) async throws -> String {
    guard case .lines(let offsetSeconds) = args.format else { return json }
    guard let messages = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else {
        throw UnreadableHistoryError()
    }
    if messages.isEmpty { return "" }
    let senders = Set(messages.compactMap(HistorySender.init(namedIn:)))
    let context = try await senderContext(senders.compactMap(\.userId).sorted(), senders.compactMap(\.chatId).sorted())
    return historyLines(messages, senders: senders, context: context, offsetSeconds: offsetSeconds)
}

/// Not an empty answer: that would say the chat has no messages.
private struct UnreadableHistoryError: LocalizedError {
    var errorDescription: String? {
        "the history could not be read as a list of messages, so it cannot be written as lines; try format json"
    }
}

/// Who wrote a received message.
private enum HistorySender: Hashable {
    case user(Int64)
    case chat(Int64)

    /// Nil for an outgoing or unsent message, and for one that carries no sender (a record the local cache cannot decode).
    init?(namedIn message: [String: Any]) {
        guard message["is_outgoing"] as? Bool != true, message["sending_state"] == nil, let sender = message["sender"] as? [String: Any] else { return nil }
        if let id = (sender["user_id"] as? NSNumber)?.int64Value {
            self = .user(id)
        } else if let id = (sender["chat_id"] as? NSNumber)?.int64Value {
            self = .chat(id)
        } else {
            return nil
        }
    }

    var userId: Int64? { if case .user(let id) = self { return id } else { return nil } }
    var chatId: Int64? { if case .chat(let id) = self { return id } else { return nil } }
    var id: Int64 { userId ?? chatId ?? 0 }

    func name(in context: SenderContext) -> String {
        switch self {
        case .user(let id): return context.userNames[id] ?? "User \(id)"
        case .chat(let id): return context.chatTitles[id] ?? "Chat \(id)"
        }
    }
}

private func historyLines(_ messages: [[String: Any]], senders: Set<HistorySender>, context: SenderContext,
                          offsetSeconds: Int) -> String {
    let labels = context.namesSenders ? senderLabels(senders, context: context) : [:]
    let time = DateFormatter()
    time.locale = Locale(identifier: "en_US_POSIX")
    time.calendar = Calendar(identifier: .gregorian)
    time.timeZone = TimeZone(secondsFromGMT: offsetSeconds)
    time.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    let offset = formatUTCOffset(offsetSeconds)

    let lines = messages.map { message -> String in
        let id = (message["id"] as? NSNumber).map { "\($0.int64Value)" } ?? "?"
        let date = (message["date"] as? NSNumber).map {
            time.string(from: Date(timeIntervalSince1970: $0.doubleValue)) + offset
        } ?? "-"
        // First the state: the local cache stores what you send to yourself as not outgoing.
        let direction = (message["sending_state"] as? String).map { "out-" + $0 }
            ?? (message["is_outgoing"] as? Bool).map { $0 ? "out" : "in" } ?? "?"
        let sender = HistorySender(namedIn: message).flatMap { labels[$0] }.map { $0 + ": " } ?? ""
        return "\(id) \(date) \(direction)\(replyMark(message)) \(sender)\(oneLine(messageLineBody(message)))"
    }
    guard !labels.isEmpty else { return lines.joined(separator: "\n") }
    let ids = Dictionary(uniqueKeysWithValues: labels.map { ($1, $0.id) })
    return (["senders: " + compactJSON(ids)] + lines).joined(separator: "\n")
}

/// What follows the direction of a reply, without a space (#222): the part of a line before its third space
/// holds nothing people wrote, so a text that looks like a mark is not one. The quote is only in the JSON.
private func replyMark(_ message: [String: Any]) -> String {
    guard let reply = message["reply_to"] as? [String: Any] else { return "" }
    if reply["type"] as? String == "story" { return ">story" }
    guard let id = (reply["message_id"] as? NSNumber)?.int64Value, let chat = (reply["chat_id"] as? NSNumber)?.int64Value else {
        return ">?"
    }
    return chat == (message["chat_id"] as? NSNumber)?.int64Value ? ">\(id)" : ">\(chat)/\(id)"
}

/// One label per sender, as the lines write it and all different. People choose their own names, so a
/// colon in one is escaped, and the id follows an equal name, one with a parenthesis (it could end in
/// someone's id) and one with a default-ignorable character such as U+200B. The labels with an id then
/// end in different ids, and those without have no parenthesis. Other names that only look alike, by
/// their letters or by a blank such as U+00A0 or U+2800, get no id; as keys they still differ.
private func senderLabels(_ senders: Set<HistorySender>, context: SenderContext) -> [HistorySender: String] {
    let names = Dictionary(uniqueKeysWithValues: senders.map { ($0, oneLine($0.name(in: context), escapingColons: true)) })
    let uses = Dictionary(names.values.map { ($0, 1) }, uniquingKeysWith: +)
    return Dictionary(uniqueKeysWithValues: names.map { sender, name in
        let needsId = uses[name] != 1 || name.unicodeScalars.contains {
            $0 == "(" || $0 == ")" || $0.properties.isDefaultIgnorableCodePoint
        }
        return (sender, needsId ? "\(name) (\(sender.id))" : name)
    })
}

/// `text` on one line, each backslash as `\\` and each line break as `\n`. More than CR and LF count as
/// breaks, since some readers end a line at the others too: a message must not be able to look like two.
/// By scalar, so that a combining mark after a break does not hide it (#76). In a name each colon is
/// written `\:`, so that the first bare one ends the name.
internal func oneLine(_ text: String, escapingColons: Bool = false) -> String {
    var out = String.UnicodeScalarView()
    var afterCR = false
    for scalar in text.unicodeScalars {
        defer { afterCR = scalar == "\r" }
        switch scalar {
        case "\n" where afterCR: continue   // the LF of a CR LF
        case "\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}": out.append(contentsOf: #"\n"#.unicodeScalars)
        case "\\": out.append(contentsOf: #"\\"#.unicodeScalars)
        case ":" where escapingColons: out.append(contentsOf: #"\:"#.unicodeScalars)
        default: out.append(scalar)
        }
    }
    return String(out)
}

private func compactJSON(_ ids: [String: Int64]) -> String {
    guard let data = try? JSONOutput.data(ids, options: [.sortedKeys, .withoutEscapingSlashes]) else {
        return "{}"
    }
    return String(decoding: data, as: UTF8.self)
}

/// How a message object says what it replies to, for the descriptions of the tools that read messages (#222).
internal let replyIsNamed = "A reply has reply_to: type message with the message_id and chat_id of the message it answers "
    + "(both left out when Telegram does not give them) and quote, the passage of it that is shown above the reply; or type story. "
    + cacheHasNoReplies

/// Said by each reading tool that the local cache can answer: there a missing `reply_to` means nothing.
internal let cacheHasNoReplies = "Local-cache answers never have reply_to, so a message in them can be a reply."

/// The same as `replyIsNamed` for the tools whose answers have a `last_message`.
internal let lastMessageReply = "When that message is a reply it has reply_to, as get_chat_history describes it."
