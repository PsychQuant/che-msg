@preconcurrency import TDLibKit

/// The TDLib constructor name of a TDLibKit enum value, such as `messageContact` or
/// `callDiscardReasonMissed` (PsychQuant/che-msg#117).
///
/// TDLibKit generates each case from the TL constructor of the same name, so the case label is the
/// name TDLib uses; a case with a payload reflects as one child labelled with it, a case without one
/// prints as its name. Anything else gives `unknown`: a value that is not an enum case, or a name
/// that is not shaped like one, could be printed payload, such as a contact's phone number (#123).
func tdlibConstructorName<Value>(_ value: Value) -> String {
    let mirror = Mirror(reflecting: value)
    guard mirror.displayStyle == .enum else { return "unknown" }
    let name = mirror.children.first.map { $0.label ?? "" } ?? String(describing: value)
    return isTDLibConstructorName(name) ? name : "unknown"
}

/// True when `name` is an ASCII lower-case letter followed by nothing but ASCII letters and digits.
func isTDLibConstructorName(_ name: String) -> Bool {
    guard let first = name.unicodeScalars.first, ("a"..."z").contains(first) else { return false }
    return name.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
}

/// The fields of a message whose content `messageToDict` does not map (its `type` is `other`):
/// `content_type`, the TDLib constructor name, always; and for seven kinds what the content says
/// (PsychQuant/che-msg#117). The list is closed: any other kind gives `content_type` only.
///
/// A contact's phone number and vCard are left out: another person's details, not needed to tell
/// what the message is.
func unmappedContentFields(_ content: MessageContent) -> [String: Any] {
    var fields: [String: Any] = ["content_type": tdlibConstructorName(content)]
    switch content {
    case .messageContact(let message):
        let name = [message.contact.firstName, message.contact.lastName].filter { !$0.isEmpty }.joined(separator: " ")
        fields["contact_name"] = name
        if message.contact.userId != 0 { fields["contact_user_id"] = message.contact.userId }
    case .messageDice(let dice):
        fields["emoji"] = dice.emoji
        if dice.value != 0 { fields["value"] = dice.value }   // 0: no final state yet
    case .messageCall(let call):
        fields["duration"] = call.duration
        fields["is_video"] = call.isVideo
        fields["discard_reason"] = tdlibConstructorName(call.discardReason)
    case .messageStory(let story):
        fields["story_poster_chat_id"] = story.storyPosterChatId
        fields["story_id"] = story.storyId
        fields["via_mention"] = story.viaMention
    case .messageVenue(let message):
        fields["title"] = message.venue.title
        fields["address"] = message.venue.address
        fields["latitude"] = message.venue.location.latitude
        fields["longitude"] = message.venue.location.longitude
    case .messageAnimatedEmoji(let emoji):
        fields["emoji"] = emoji.emoji
    case .messagePinMessage(let pin):
        if pin.messageId != 0 { fields["pinned_message_id"] = pin.messageId }   // 0: not known
    default:
        break
    }
    return fields
}
