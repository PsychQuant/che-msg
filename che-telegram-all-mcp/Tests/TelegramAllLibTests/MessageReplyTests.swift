import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// "Message objects say what they reply to" (telegram-history-export; PsychQuant/che-msg#222).
/// Synthetic messages only.
final class MessageReplyTests: XCTestCase {
    private func reply(to id: Int64, in chat: Int64, quote: String? = nil) -> MessageReplyTo {
        .messageReplyToMessage(MessageReplyToMessage(
            chatId: chat, checklistTaskId: 0, content: nil, messageId: id, origin: nil, originSendDate: 0,
            quote: quote.map { TextQuote(isManual: true, position: 0, text: FormattedText(entities: [], text: $0)) }))
    }

    private func json(_ object: [String: Any]?) throws -> String? {
        try object.map {
            String(decoding: try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]), as: UTF8.self)
        }
    }

    // spectra-scenario: telegram-history-export / A reply in the message JSON / what each reply carries
    func testWhatEachReplyCarries() throws {
        let story = MessageReplyTo.messageReplyToStory(MessageReplyToStory(storyId: 7, storyPosterChatId: 1001))
        let rows: [(MessageReplyTo?, String?)] = [
            (nil, nil),
            (reply(to: 5_242_880, in: 777), #"{"chat_id":777,"message_id":5242880,"type":"message"}"#),
            (reply(to: 5_242_880, in: 777, quote: "these two"),
             #"{"chat_id":777,"message_id":5242880,"quote":"these two","type":"message"}"#),
            (reply(to: 5_242_880, in: 777, quote: ""), #"{"chat_id":777,"message_id":5242880,"type":"message"}"#),
            (reply(to: 0, in: 0, quote: "from elsewhere"), #"{"quote":"from elsewhere","type":"message"}"#),
            (reply(to: 0, in: 777), #"{"type":"message"}"#),
            (reply(to: 5_242_880, in: 0), #"{"type":"message"}"#),
            (story, #"{"story_id":7,"story_poster_chat_id":1001,"type":"story"}"#),
        ]
        for (reply, expected) in rows {
            XCTAssertEqual(try json(replyFields(reply)), expected, "\(String(describing: reply))")
        }
    }

    /// A text message as TDLib sends it, with `replyTo` as its `reply_to`.
    private func decoded(id: Int64, replyTo: String) throws -> Message {
        let json = #"""
            {"@type":"message","id":\#(id),"sender_id":{"@type":"messageSenderUser","user_id":1001},"chat_id":777,
             "sending_state":null,"scheduling_state":null,"is_outgoing":false,"is_pinned":false,"is_from_offline":false,
             "can_be_saved":true,"has_timestamped_media":true,"is_channel_post":false,"is_paid_star_suggested_post":false,
             "is_paid_ton_suggested_post":false,"contains_unread_mention":false,"date":1760000000,"edit_date":0,
             "forward_info":null,"import_info":null,"interaction_info":null,"unread_reactions":[],"fact_check":null,
             "suggested_post_info":null,"reply_to":\#(replyTo),"topic_id":null,"self_destruct_type":null,
             "self_destruct_in":0.0,"auto_delete_in":0.0,"via_bot_user_id":0,"sender_business_bot_user_id":0,
             "sender_boost_count":0,"paid_message_star_count":0,"author_signature":"","media_album_id":"0","effect_id":"0",
             "restriction_info":null,"summary_language_code":"","reply_markup":null,
             "content":{"@type":"messageText","text":{"@type":"formattedText","text":"both of them","entities":[]},
                        "link_preview":null,"link_preview_options":null}}
            """#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Message.self, from: Data(json.utf8))
    }

    // spectra-scenario: telegram-history-export / A reply in the message JSON / a reply decoded from TDLib's own JSON
    func testAReplyDecodedFromTDLibsJSON() throws {
        let reply = try decoded(id: 6_291_456, replyTo: #"""
            {"@type":"messageReplyToMessage","chat_id":777,"message_id":5242880,"quote":null,"checklist_task_id":0,
             "origin":null,"origin_send_date":0,"content":null}
            """#)
        XCTAssertEqual(try json(messageToDict(reply)), #"{"chat_id":777,"date":1760000000,"id":6291456,"is_outgoing":false,"#
            + #""reply_to":{"chat_id":777,"message_id":5242880,"type":"message"},"#
            + #""sender":{"type":"user","user_id":1001},"text":"both of them","type":"text"}"#)
        XCTAssertEqual(try json(messageToDict(decoded(id: 7_340_032, replyTo: "null"))),
                       #"{"chat_id":777,"date":1760000000,"id":7340032,"is_outgoing":false,"#
                           + #""sender":{"type":"user","user_id":1001},"text":"both of them","type":"text"}"#)
    }

    // spectra-scenario: telegram-history-export / A reply in the local cache / a cached reply
    func testTheLocalCacheDoesNotGiveTheReply() {
        let record = LocalReaderRecords.message(id: 6_291_456, sender: 1001, date: 1_760_000_000, text: "both of them")
        let message = TDLibMessageDecoder.message(
            chatId: 777, messageId: 6_291_456, senderColumn: 1001, data: record + [UInt8](repeating: 7, count: 32)).dictionary
        XCTAssertEqual(message["text"] as? String, "both of them")
        XCTAssertNil(message["reply_to"])
    }
}
