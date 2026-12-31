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

    // spectra-scenario: telegram-history-export / A reply in the message JSON / a reply decoded from TDLib's own JSON
    func testAReplyDecodedFromTDLibsJSON() throws {
        let reply = try TDLibMessageJSON.message(id: 6_291_456, replyTo: #"""
            {"@type":"messageReplyToMessage","chat_id":777,"message_id":5242880,"quote":null,"checklist_task_id":0,
             "origin":null,"origin_send_date":0,"content":null}
            """#)
        XCTAssertEqual(try json(messageToDict(reply)), #"{"chat_id":777,"date":1760000000,"id":6291456,"is_outgoing":false,"#
            + #""reply_to":{"chat_id":777,"message_id":5242880,"type":"message"},"#
            + #""sender":{"type":"user","user_id":1001},"text":"both of them","type":"text"}"#)
        XCTAssertEqual(try json(messageToDict(TDLibMessageJSON.message(id: 7_340_032))),
                       #"{"chat_id":777,"date":1760000000,"id":7340032,"is_outgoing":false,"#
                           + #""sender":{"type":"user","user_id":1001},"text":"both of them","type":"text"}"#)
    }

    // spectra-scenario: telegram-history-export / A reply in the answer of a change / no reply_to after a change
    func testTheAnswerOfAChangeHasNoReply() throws {
        let reply = try TDLibMessageJSON.message(id: 6_291_456, replyTo: #"""
            {"@type":"messageReplyToMessage","chat_id":777,"message_id":5242880,"checklist_task_id":0,"origin":null,
             "origin_send_date":0,"content":null,"quote":{"@type":"textQuote","position":0,"is_manual":true,
             "text":{"@type":"formattedText","text":"these two","entities":[]}}}
            """#)
        XCTAssertEqual((messageToDict(reply)["reply_to"] as? [String: Any])?["quote"] as? String, "these two")
        XCTAssertNil(messageToDict(reply, reply: false)["reply_to"])
        // The tools ask TDLib, so that they pass `reply: false` can only be read in the source.
        let methods = try source("TelegramAllLib/TDLibClient.swift").components(separatedBy: "    public func ").dropFirst()
            .map { $0.components(separatedBy: "\n    }\n")[0] }
        for name in ["sendMessage(", "editMessage(", "forwardMessages(", "createGroup("] {
            let body = try XCTUnwrap(methods.first { $0.hasPrefix(name) }, name)
            XCTAssertEqual(body.components(separatedBy: "ToDict(").count, 2, name)
            XCTAssertTrue(body.contains(", reply: false)"), name)
        }
    }

    // spectra-scenario: telegram-history-export / A reply in every output that reads / outputs that keep the reply
    func testEveryOutputThatReadsKeepsTheReply() throws {
        let client = try source("TelegramAllLib/TDLibClient.swift")
        let methods = client.components(separatedBy: "    public func ").dropFirst().map { $0.components(separatedBy: "\n    }\n")[0] }
        for (name, object) in [("getChatHistory(", "messageToDict("), ("searchMessages(", "messageToDict("), ("getChats(", "chatToDict("),
                               ("searchChats(", "chatToDict("), ("getChat(", "chatToDict(")] {
            let body = try XCTUnwrap(methods.first { $0.hasPrefix(name) }, name)
            XCTAssertTrue(body.contains(object), name)
            XCTAssertFalse(body.contains("reply:"), name)
        }
        XCTAssertTrue(client.contains("func chatToDict(_ chat: Chat, reply: Bool = true)"))
        XCTAssertTrue(client.contains(#"dict["last_message"] = messageToDict(lastMsg, reply: reply)"#))
        let commands = try source("telegram-all/TelegramAllCLI.swift")
        for call in ["client.getChatHistory(", "client.searchMessages(", "client.getChats("] { XCTAssertTrue(commands.contains(call), call) }
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources").appendingPathComponent(path), encoding: .utf8)
    }

    // spectra-scenario: telegram-history-export / A reply in the local cache / a cached reply
    func testTheLocalCacheDoesNotGiveTheReply() {
        // Bit 29 announces the next flag word; bit 11 of the third is TDLib's `has_replied_message_info`, whose data
        // follow the content. Bit 14 of the first is the reply of older records, an id before the content.
        for legacy in [false, true] {
            var w = TLWriter()
            w.int32(57)
            w.uint32(1 << 10 | 1 << 29 | (legacy ? 1 << 14 : 0))
            w.uint32(1 << 29)
            w.uint32(legacy ? 0 : 1 << 11)
            w.int64(6_291_456); w.int64(1001); w.int32(1_760_000_000)
            if legacy { w.int64(5_242_880) }
            w.int32(0); w.uint32(0); w.string("both of them"); w.int32(0)
            if !legacy { w.int32(1); w.int64(5_242_880) }
            let message = TDLibMessageDecoder.message(chatId: 777, messageId: 6_291_456, senderColumn: 1001, data: w.bytes).dictionary
            XCTAssertEqual(message["text"] as? String, "both of them", "legacy: \(legacy)")
            XCTAssertNil(message["reply_to"], "legacy: \(legacy)")
        }
    }
}
