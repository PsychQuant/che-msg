import Foundation

/// The body of a message as both Markdown writers write it — `dump_chat_to_markdown` and the
/// archive's day files (PsychQuant/che-msg#82). Each writer brings its own label (`[voice]` in
/// the dump, `[voice_note](media/<id>/)` in the archive); the detail after it is defined here once.
/// A message of type `other` gets its whole body here (#122).
enum MessageBody {
    /// A text message's text; for type `other`, or no type, what `unmapped` gives; otherwise
    /// `placeholder`, then a space and the inline detail when there is one, then a poll's option lines.
    static func render(_ message: [String: Any], placeholder: String) -> String {
        let type = (message["type"] as? String) ?? "other"
        if type == "text" { return (message["text"] as? String) ?? "" }
        if type == "other" { return unmapped(message) }
        let detail = detail(of: message)
        let head = detail.inline.map { "\(placeholder) \($0)" } ?? placeholder
        return ([head] + detail.lines).joined(separator: "\n")
    }

    /// What a non-text message carries, by type: a poll's question and one `- <option>` line per
    /// non-empty option; a sticker's emoji; a location's `<latitude>,<longitude>`; any other
    /// type's caption. A missing or empty value is none — as everything is for a message read
    /// from the local cache, which decodes none of these fields.
    static func detail(of message: [String: Any]) -> (inline: String?, lines: [String]) {
        switch message["type"] as? String {
        case "poll":
            let options = (message["options"] as? [String] ?? []).filter { !$0.isEmpty }
            return (nonEmpty(message["question"]), options.map { "- " + oneLine($0) })
        case "sticker":
            return (nonEmpty(message["emoji"]), [])
        case "location":
            guard let latitude = coordinate(message["latitude"]), let longitude = coordinate(message["longitude"]) else {
                return (nil, [])
            }
            return ("\(plainDecimal(latitude)),\(plainDecimal(longitude))", [])
        default:
            return (nonEmpty(message["caption"]), [])
        }
    }

    /// The body of a message of type `other`, by its `content_type` (telegram-history-export,
    /// "Labels of messages of type other"; #122). The table is closed: a content without a label
    /// here is written as `[other: <content_type>]`. A one-emoji message is written as its emoji,
    /// as the local cache, which reads it as text, writes it (#124).
    private static func unmapped(_ message: [String: Any]) -> String {
        // Only a constructor name is written: anything else could be printed content (#123).
        guard let contentType = message["content_type"] as? String, isTDLibConstructorName(contentType) else { return "[other]" }
        let field: (String) -> String? = { nonEmpty(message[$0]).map(oneLine) }
        let labelled: (String, [String?], String) -> String = { label, details, separator in
            let detail = details.compactMap { $0 }.joined(separator: separator)
            return detail.isEmpty ? label : "\(label) \(detail)"
        }
        switch contentType {
        case "messageAnimatedEmoji": return nonEmpty(message["emoji"]) ?? "[other: \(contentType)]"
        case "messageContact": return labelled("[contact]", [field("contact_name")], "")
        case "messageVenue": return labelled("[venue]", [field("title"), field("address")], ", ")
        case "messageDice": return labelled("[dice]", [field("emoji"), wholeNumber(message["value"])], " ")
        case "messageCall": return "[call]"
        case "messageStory": return "[story]"
        case "messagePinMessage": return "[pin]"
        default: return "[other: \(contentType)]"
        }
    }

    /// `value` with the fewest digits that read back as the same `Double` (Swift's own
    /// description), in positional notation: `1e-05` becomes `0.00001`. Only the decimal point
    /// moves, so nothing is rounded.
    static func plainDecimal(_ value: Double) -> String {
        let text = "\(value)"
        guard let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }),
              let exponent = Int(text[text.index(after: e)...]) else { return text }
        var mantissa = text[..<e]
        let sign = mantissa.hasPrefix("-") ? "-" : ""
        if !sign.isEmpty { mantissa = mantissa.dropFirst() }
        let point = mantissa.firstIndex(of: ".").map { mantissa.distance(from: mantissa.startIndex, to: $0) }
            ?? mantissa.count
        let digits = mantissa.filter { $0 != "." }
        let position = point + exponent
        if position <= 0 { return sign + "0." + String(repeating: "0", count: -position) + digits }
        if position >= digits.count {
            return sign + digits + String(repeating: "0", count: position - digits.count) + ".0"
        }
        return sign + digits.prefix(position) + "." + digits.dropFirst(position)
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The digits of a whole number, from JSON (`NSNumber`, but not a boolean) or from `messageToDict` (`Int`).
    private static func wholeNumber(_ value: Any?) -> String? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID() else { return nil }
        return (number as? Int).map(String.init)
    }

    /// A finite number, from JSON (`NSNumber`) or from `messageToDict` (`Double`).
    private static func coordinate(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID(),
              number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    /// One line for a poll option or a detail of an unmapped message: a line break inside it becomes
    /// a space, found by scalar so that a mark after it does not hide it.
    private static func oneLine(_ text: String) -> String {
        ScalarText.replacingLineBreaks(in: text, with: " ")
    }
}

/// The body of `message` (its JSON object) for `get_chat_history`'s line format (#100): what the
/// archive's day files write, with `[<type>]` as the label instead of a media link.
public func messageLineBody(_ message: [String: Any]) -> String {
    MessageBody.render(message, placeholder: "[\((message["type"] as? String) ?? "other")]")
}
