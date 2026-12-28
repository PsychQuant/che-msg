import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// `forward_messages` reads TDLib's answer itself (PsychQuant/che-msg#130):
/// TDLib answers `null` for a message it could not forward, which TDLibKit's
/// `[Message]` cannot hold, and a message whose fields do not decode keeps
/// its id and sending state.
final class ForwardResultTests: XCTestCase {
    static func message(id: Int64, chatId: Int64 = 42, sendingState: MessageSendingState? = nil) -> Message {
        Message(
            authorSignature: "", autoDeleteIn: 0, canBeSaved: true, chatId: chatId, containsUnreadMention: false,
            content: .messageText(MessageText(linkPreview: nil, linkPreviewOptions: nil,
                                              text: FormattedText(entities: [], text: "forwarded"))),
            date: 1_760_000_000, editDate: 0, effectId: 0, factCheck: nil, forwardInfo: nil, hasTimestampedMedia: false,
            id: id, importInfo: nil, interactionInfo: nil, isChannelPost: false, isFromOffline: false, isOutgoing: true,
            isPaidStarSuggestedPost: false, isPaidTonSuggestedPost: false, isPinned: false, mediaAlbumId: 0,
            paidMessageStarCount: 0, replyMarkup: nil, replyTo: nil, restrictionInfo: nil, schedulingState: nil,
            selfDestructIn: 0, selfDestructType: nil, senderBoostCount: 0, senderBusinessBotUserId: 0,
            senderId: .messageSenderUser(MessageSenderUser(userId: 7)), sendingState: sendingState,
            suggestedPostInfo: nil, summaryLanguageCode: "", topicId: nil, unreadReactions: [], viaBotUserId: 0)
    }

    /// A message as TDLib writes it: snake_case keys.
    static func json(_ message: Message) throws -> String {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return String(decoding: try encoder.encode(message), as: UTF8.self)
    }

    private let pending = MessageSendingState.messageSendingStatePending(MessageSendingStatePending(sendingId: 0))

    /// The entries for `ids` when TDLib answers with `messages` (JSON), after `updates`.
    private func entries(_ ids: [Int64], messages: String, updates: [(SendKey, SendOutcome)] = [],
                         fields: @escaping (Message) -> [String: Any] = { _ in ["text": "forwarded"] }) async -> [[String: Any]] {
        let waiter = SendResultWaiter()
        for (key, outcome) in updates { waiter.record(outcome, for: key) }
        return await ForwardResult.report(
            answer: Data(#"{"@type":"messages","total_count":\#(ids.count),"messages":\#(messages)}"#.utf8),
            sourceIds: ids, waiter: waiter, timeout: .milliseconds(50), fields: fields)
    }

    private func key(_ id: Int64, chat: Int64 = 42) -> SendKey { SendKey(chatId: chat, messageId: id) }

    private func assertNotForwarded(_ entry: [String: Any], _ label: String = "") {
        XCTAssertEqual(entry["status"] as? String, "failed", label)
        XCTAssertEqual((entry["error"] as? [String: Any])?["message"] as? String, ForwardResult.notForwardedMessage, label)
    }

    private func assertUnreadable(_ entry: [String: Any], _ label: String = "") {
        XCTAssertEqual(entry["status"] as? String, "unconfirmed", label)
        XCTAssertNil(entry["id"], label)
        XCTAssertNil(entry["error"], label)
        XCTAssertEqual(entry["note"] as? String, ForwardResult.unreadableNote, label)
    }

    // spec-example: telegram-all-lib / Forward result with a null entry is read per message
    func testForwardResultWithANullEntryIsReadPerMessage() async throws {
        let first = try Self.json(Self.message(id: 301))
        let third = try Self.json(Self.message(id: 303, sendingState: pending))
        let messages = "[\(first),null,\(third)]"
        // Nothing has arrived for message 303: it is still pending.
        let pendingThird = await entries([11, 12, 13], messages: messages)[2]
        XCTAssertEqual(pendingThird["status"] as? String, "unconfirmed")
        XCTAssertEqual(pendingThird["id"] as? Int64, 303)
        XCTAssertEqual(pendingThird["note"] as? String, SendSettle.unconfirmedNote)
        let got = await entries([11, 12, 13], messages: messages, updates: [(key(303), .sent(messageId: 7003))])
        XCTAssertEqual(got.map { $0["source_message_id"] as? Int64 }, [11, 12, 13])
        XCTAssertEqual(got[0]["status"] as? String, "sent")
        XCTAssertEqual(got[0]["id"] as? Int64, 301)
        assertNotForwarded(got[1])
        XCTAssertEqual(got[2]["status"] as? String, "sent")
        XCTAssertEqual(got[2]["id"] as? Int64, 7003)
    }

    // spec-example: telegram-all-lib / Forwarded entry without decodable fields keeps its result
    func testForwardedEntryWithoutDecodableFieldsKeepsItsResult() async {
        let got = await entries([11], messages: #"[{"@type":"message","id":304,"chat_id":42,"content":{"@type":"messageUnknownFutureType"}}]"#)
        XCTAssertEqual(got[0]["id"] as? Int64, 304)
        XCTAssertEqual(got[0]["status"] as? String, "sent")
        XCTAssertNil(got[0]["text"])
    }

    // spec-example: telegram-all-lib / Unreadable forward answers are unconfirmed
    func testUnreadableForwardAnswersAreUnconfirmed() async {
        let sent301 = #"{"id":301,"chat_id":42}"#
        for messages in ["null", "[\(sent301)]"] {
            let got = await entries([11, 12], messages: messages)
            XCTAssertEqual(got.map { $0["source_message_id"] as? Int64 }, [11, 12], messages)
            for entry in got { assertUnreadable(entry, messages) }
        }
        for unreadable in ["7", #"{"chat_id":42}"#] {
            let got = await entries([11, 12], messages: "[\(sent301),\(unreadable)]")
            XCTAssertEqual(got[0]["status"] as? String, "sent", unreadable)
            XCTAssertEqual(got[0]["id"] as? Int64, 301, unreadable)
            assertUnreadable(got[1], unreadable)
        }
        let got = await entries([11, 12], messages: #"[null,{"id":302,"chat_id":42}]"#)
        assertNotForwarded(got[0])
        XCTAssertEqual(got[1]["status"] as? String, "sent")
        XCTAssertEqual(got[1]["id"] as? Int64, 302)
    }

    // spec-example: telegram-all-lib / An object of another type is not read
    func testAnObjectOfAnotherTypeIsNotRead() async {
        for answer in [#"{"@type":"ok","messages":[null]}"#, #"{"@type":"messages","messages":[{"@type":"chat","id":301,"chat_id":42}]}"#] {
            let got = await ForwardResult.report(answer: Data(answer.utf8), sourceIds: [11], waiter: SendResultWaiter(),
                                                 timeout: .milliseconds(50), fields: { _ in [:] })
            XCTAssertEqual(got.count, 1, answer)
            assertUnreadable(got[0], answer)
        }
        let got = await entries([11], messages: #"[{"@type":"message","id":301,"chat_id":42}]"#)
        XCTAssertEqual(got[0]["status"] as? String, "sent")
        XCTAssertEqual(got[0]["id"] as? Int64, 301)
    }

    // spectra-scenario: telegram-all-lib / An answer departs from TDLib's format in a way that is not named / An answer outside the documented format still has one entry per id
    func testAnAnswerOutsideTheDocumentedFormatStillHasOneEntryPerId() async {
        for item in [#"{"@type":null,"id":301,"chat_id":42}"#, #"{"id":301,"chat_id":42,"sending_state":7}"#,
                     #"{"id":301,"chat_id":42,"sending_state":{"@type":"messageSendingStateFailed","error":{"code":4000000000,"message":"X"}}}"#] {
            let got = await entries([11, 12], messages: "[\(item),null]")
            XCTAssertEqual(got.map { $0["source_message_id"] as? Int64 }, [11, 12], item)
            XCTAssertTrue(["sent", "failed", "deleted", "unconfirmed"].contains(got[0]["status"] as? String), item)
            assertNotForwarded(got[1], item)
        }
    }

    func testTheUnreadableNoteSaysTheMessageMayHaveBeenForwarded() {
        for phrase in ["could not be read", "may have been forwarded", "Check the chat before forwarding again"] {
            XCTAssertTrue(ForwardResult.unreadableNote.contains(phrase), phrase)
        }
    }

    func testAFailedStateKeepsTDLibsError() async {
        let got = await entries([11], messages: #"[{"id":305,"chat_id":42,"sending_state":{"@type":"messageSendingStateFailed","error":{"@type":"error","code":403,"message":"CHAT_WRITE_FORBIDDEN"}}}]"#)
        XCTAssertEqual(got[0]["status"] as? String, "failed")
        XCTAssertEqual((got[0]["error"] as? [String: Any])?["message"] as? String, "CHAT_WRITE_FORBIDDEN")
    }

    // spec-example: telegram-all-lib / The type of a sending state decides how it is read
    func testTheTypeOfASendingStateDecidesHowItIsRead() async throws {
        let update = #"{"@type":"updateMessageSendSucceeded","old_message_id":306,"message":{"id":7006,"chat_id":42}}"#
        let results = SendResultUpdate.read(Data(update.utf8)).map { ($0.key, $0.outcome) }
        XCTAssertEqual(results.count, 1)
        let rows: [(state: String, expected: String)] = [
            (#"{"@type":"messageSendingStateFuture","error":"x"}"#, "sent"), ("{}", "sent"),
            (#"{"@type":"messageSendingStateFailed","error":{"code":400,"message":"PEER_ID_INVALID"}}"#, "failed"),
            (#"{"@type":"messageSendingStateFailed"}"#, "unreadable"),
        ]
        for (state, expected) in rows {
            let got = await entries([11], messages: #"[{"id":306,"chat_id":42,"sending_state":\#(state)}]"#,
                                    updates: results)[0]
            if expected == "unreadable" { assertUnreadable(got, state); continue }
            XCTAssertEqual(got["status"] as? String, expected, state)
            XCTAssertEqual(got["id"] as? Int64, expected == "sent" ? 7006 : nil, state)
            XCTAssertEqual((got["error"] as? [String: Any])?["message"] as? String, expected == "failed" ? "PEER_ID_INVALID" : nil, state)
        }
    }

    func testTheResultIsMatchedByTheChatIdInTheAnswer() async {
        let got = await entries([11], messages: #"[{"id":307,"chat_id":43,"sending_state":{"@type":"messageSendingStatePending"}}]"#,
                                    updates: [(key(307, chat: 43), .sent(messageId: 7007))])
        XCTAssertEqual(got[0]["id"] as? Int64, 7007)
    }

    // spec-example: telegram-all-lib / Forward report keeps the input order
    func testForwardReportKeepsTheInputOrder() async throws {
        let first = try Self.json(Self.message(id: 301, sendingState: pending))
        let third = try Self.json(Self.message(id: 303, sendingState: pending))
        let got = await entries([11, 12, 13], messages: "[\(first),null,\(third)]", updates: [(key(301), .sent(messageId: 7001))])
        XCTAssertEqual(got.map { $0["source_message_id"] as? Int64 }, [11, 12, 13])
        XCTAssertEqual(got[0]["status"] as? String, "sent")
        XCTAssertEqual(got[0]["id"] as? Int64, 7001)
        XCTAssertEqual(got[0]["text"] as? String, "forwarded")
        assertNotForwarded(got[1])
        XCTAssertEqual(got[2]["status"] as? String, "unconfirmed")
        XCTAssertEqual(got[2]["id"] as? Int64, 303)
        XCTAssertEqual(got[2]["note"] as? String, SendSettle.unconfirmedNote)
    }

    func testOnlySentEntriesCarryTheMessagesFields() async throws {
        let messages = try (401...403).map { try Self.json(Self.message(id: $0, sendingState: pending)) }.joined(separator: ",")
        let got = await entries([21, 22, 23], messages: "[\(messages)]",
                                    updates: [(key(401), .failed(code: 403, message: "CHAT_WRITE_FORBIDDEN")), (key(402), .deleted)])
        XCTAssertEqual(got.map { $0["status"] as? String }, ["failed", "deleted", "unconfirmed"])
        XCTAssertEqual((got[0]["error"] as? [String: Any])?["code"] as? Int, 403)
        for entry in got { XCTAssertNil(entry["text"]) }
    }
}
