import Foundation
@preconcurrency import TDLibKit

/// Messages decoded from JSON as TDLib sends it, for tests of what a tool answers with: `Message` has too many
/// fields to build one by one. Synthetic only.
enum TDLibMessageJSON {
    /// A text message of chat 777, with these JSON values as its `reply_to` and `sending_state`.
    static func message(id: Int64, replyTo: String = "null", sendingState: String = "null") throws -> Message {
        let json = #"""
            {"@type":"message","id":\#(id),"sender_id":{"@type":"messageSenderUser","user_id":1001},"chat_id":777,
             "sending_state":\#(sendingState),"scheduling_state":null,"is_outgoing":false,"is_pinned":false,"is_from_offline":false,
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
}
