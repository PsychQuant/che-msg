import XCTest
import TDLibKit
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

    // spec-example: telegram-all-lib / Forward result with a null entry is read per message
    func testForwardResultWithANullEntryIsReadPerMessage() throws {
        let answer = #"{"@type":"messages","total_count":3,"messages":["#
            + (try Self.json(Self.message(id: 301))) + ",null,"
            + (try Self.json(Self.message(id: 303, sendingState: pending))) + "]}"
        let read = try ForwardResult.read(Data(answer.utf8))
        XCTAssertEqual(read.count, 3)
        XCTAssertEqual(read[0]?.id, 301)
        XCTAssertEqual(read[0]?.state, .sent)
        XCTAssertEqual(read[0]?.message?.id, 301)
        XCTAssertNil(read[1])
        XCTAssertEqual(read[2]?.id, 303)
        XCTAssertEqual(read[2]?.state, .pending)
    }

    // spec-example: telegram-all-lib / Forwarded entry without decodable fields keeps its result
    func testForwardedEntryWithoutDecodableFieldsKeepsItsResult() throws {
        let answer = #"{"@type":"messages","total_count":1,"messages":[{"@type":"message","id":304,"chat_id":42,"content":{"@type":"messageUnknownFutureType"}}]}"#
        let read = try ForwardResult.read(Data(answer.utf8))
        XCTAssertEqual(read.count, 1)
        XCTAssertEqual(read[0]?.id, 304)
        XCTAssertEqual(read[0]?.state, .sent)
        XCTAssertNil(read[0]?.message)
    }

    func testAFailedStateKeepsTDLibsError() throws {
        let answer = #"{"@type":"messages","total_count":1,"messages":[{"id":305,"chat_id":42,"sending_state":{"@type":"messageSendingStateFailed","error":{"@type":"error","code":403,"message":"CHAT_WRITE_FORBIDDEN"}}}]}"#
        let read = try ForwardResult.read(Data(answer.utf8))
        XCTAssertEqual(read.first??.state, .failed(code: 403, message: "CHAT_WRITE_FORBIDDEN"))
    }

    func testAnAnswerWithoutAMessageListCannotBeRead() {
        XCTAssertThrowsError(try ForwardResult.read(Data(#"{"@type":"ok"}"#.utf8)))
    }

    // spec-example: telegram-all-lib / Forward report keeps the input order
    func testForwardReportKeepsTheInputOrder() {
        let forwarded: [ForwardResult.Forwarded?] = [
            ForwardResult.Forwarded(id: 301, state: .pending, message: Self.message(id: 301, sendingState: pending)),
            nil,
            ForwardResult.Forwarded(id: 303, state: .pending, message: Self.message(id: 303, sendingState: pending)),
        ]
        let entries = ForwardResult.entries(
            sourceIds: [11, 12, 13], forwarded: forwarded,
            outcomes: [.sent(messageId: 7001), nil, .unconfirmed],
            fields: { ["id": $0.id, "chat_id": $0.chatId, "text": "forwarded"] })
        XCTAssertEqual(entries.count, 3)

        XCTAssertEqual(entries[0]["source_message_id"] as? Int64, 11)
        XCTAssertEqual(entries[0]["status"] as? String, "sent")
        XCTAssertEqual(entries[0]["id"] as? Int64, 7001)
        XCTAssertEqual(entries[0]["text"] as? String, "forwarded")

        XCTAssertEqual(entries[1]["source_message_id"] as? Int64, 12)
        XCTAssertEqual(entries[1]["status"] as? String, "failed")
        let error = entries[1]["error"] as? [String: Any]
        XCTAssertEqual(error?["message"] as? String, ForwardResult.notForwardedMessage)
        XCTAssertTrue(ForwardResult.notForwardedMessage.contains("could not forward"))

        XCTAssertEqual(entries[2]["source_message_id"] as? Int64, 13)
        XCTAssertEqual(entries[2]["status"] as? String, "unconfirmed")
        XCTAssertEqual(entries[2]["id"] as? Int64, 303)
        XCTAssertEqual(entries[2]["note"] as? String, SendSettle.unconfirmedNote)
    }

    func testFailedAndDeletedEntriesCarryTheirResult() {
        let forwarded: [ForwardResult.Forwarded?] = [
            ForwardResult.Forwarded(id: 401, state: .pending, message: nil),
            ForwardResult.Forwarded(id: 402, state: .pending, message: nil),
        ]
        let entries = ForwardResult.entries(
            sourceIds: [21, 22], forwarded: forwarded,
            outcomes: [.failed(code: 403, message: "CHAT_WRITE_FORBIDDEN"), .deleted], fields: { _ in [:] })
        XCTAssertEqual(entries[0]["status"] as? String, "failed")
        XCTAssertEqual((entries[0]["error"] as? [String: Any])?["code"] as? Int, 403)
        XCTAssertEqual(entries[1]["status"] as? String, "deleted")
        XCTAssertEqual(entries[1]["source_message_id"] as? Int64, 22)
    }

    func testAMissingAnswerEntryIsReportedFailed() {
        let entries = ForwardResult.entries(sourceIds: [31, 32], forwarded: [nil], outcomes: [nil], fields: { _ in [:] })
        XCTAssertEqual(entries.map { $0["source_message_id"] as? Int64 }, [31, 32])
        XCTAssertEqual(entries.map { $0["status"] as? String }, ["failed", "failed"])
    }
}
