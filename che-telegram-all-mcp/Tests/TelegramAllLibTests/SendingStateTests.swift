import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// A message that has not reached Telegram says so (PsychQuant/che-msg#181): a file the rate limit
/// held back looked like a sent one in `get_chat_history`.
final class SendingStateTests: XCTestCase {
    // spectra-scenario: telegram-history-export / A failed file in the history / sending states
    func testSendingStatesHaveTheirLabels() {
        let failed = MessageSendingStateFailed(
            canRetry: true, error: TDLibKit.Error(code: 429, message: "Too Many Requests: retry after 32"),
            needAnotherReplyQuote: false, needAnotherSender: false, needDropReply: false,
            requiredPaidMessageStarCount: 0, retryAfter: 32)
        XCTAssertNil(SendState(nil).label)
        XCTAssertEqual(SendState(.messageSendingStatePending(MessageSendingStatePending(sendingId: 0))).label, "pending")
        XCTAssertEqual(SendState(.messageSendingStateFailed(failed)).label, "failed")
    }

    /// A `Message` has too many fields to build here, so that every message object gets the label
    /// can only be read in the source.
    func testEveryMessageObjectGetsTheLabel() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TelegramAllLib/TDLibClient.swift"), encoding: .utf8)
        let body = try XCTUnwrap(source.components(separatedBy: "func messageToDict(").last?.components(separatedBy: "\n    }\n").first)
        XCTAssertTrue(body.contains(#"dict["sending_state"] = SendState(msg.sendingState).label"#), body)
    }

    // spectra-scenario: telegram-history-export / A failed message in the local cache / the stored flag
    func testTheLocalCacheMarksAFailedMessage() {
        func stored(_ id: Int64, failed: Bool) -> [String: Any] {
            TDLibMessageDecoder.message(
                chatId: 777, messageId: 7_340_034, senderColumn: 1000,
                data: LocalReaderRecords.message(id: id, sender: 1000, date: 1_760_000_000, outgoing: true, text: "a", failed: failed)).dictionary
        }
        XCTAssertEqual(stored(7_340_034, failed: true)["sending_state"] as? String, "failed")
        XCTAssertNil(stored(7_340_034, failed: false)["sending_state"])
        XCTAssertNil(stored(5, failed: true)["sending_state"], "a record of another message")
        // The flag comes before the content, so it is known when the content cannot be read.
        let whole = LocalReaderRecords.message(id: 7_340_034, sender: 1000, date: 1_760_000_000, outgoing: true, text: "a", failed: true)
        let cut = TDLibMessageDecoder.message(chatId: 777, messageId: 7_340_034, senderColumn: 1000, data: Array(whole.dropLast(8))).dictionary
        XCTAssertEqual(cut["type"] as? String, "unknown")
        XCTAssertEqual(cut["sending_state"] as? String, "failed")
    }

    // spectra-scenario: telegram-history-export / Send answers keep their status alone / pending when created, sent when answered
    func testSendAnswersKeepTheirStatusAlone() async throws {
        let pending: [String: Any] = ["id": Int64(101), "chat_id": Int64(42), "sending_state": "pending"]
        for outcome in [SendOutcome.sent(messageId: 5001), .unconfirmed] {
            XCTAssertNil(try SendSettle.respond(pending, outcome: outcome)["sending_state"], "\(outcome)")
        }
        let forwarded = ForwardResult.entry(.sent(messageId: 5001), temporaryId: 101, fields: pending)
        XCTAssertEqual(forwarded["id"] as? Int64, 5001)
        XCTAssertEqual(forwarded["status"] as? String, "sent")
        XCTAssertNil(forwarded["sending_state"])
    }
}
