import Foundation
@preconcurrency import TDLibKit

/// The `reply_to` of a message object (telegram-history-export, "Message objects say what they reply
/// to"; PsychQuant/che-msg#222), or nil for a message that is no reply. TDLib gives 0 for an id it does
/// not know, for example of a message in a chat the account cannot see. One id without the other would
/// name the wrong message, so then both are left out.
internal func replyFields(_ reply: MessageReplyTo?) -> [String: Any]? {
    switch reply {
    case nil:
        return nil
    case .messageReplyToMessage(let message):
        var fields: [String: Any] = ["type": "message"]
        if message.messageId != 0, message.chatId != 0 {
            fields["message_id"] = message.messageId
            fields["chat_id"] = message.chatId
        }
        if let quote = message.quote?.text.text, !quote.isEmpty { fields["quote"] = quote }
        return fields
    case .messageReplyToStory(let story):
        return ["type": "story", "story_id": story.storyId, "story_poster_chat_id": story.storyPosterChatId]
    }
}
