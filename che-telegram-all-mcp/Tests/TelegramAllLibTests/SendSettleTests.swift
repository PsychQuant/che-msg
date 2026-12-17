import XCTest
import TDLibKit
@testable import TelegramAllLib

/// The shared send-result step of text, forwarded and file messages
/// (PsychQuant/che-msg#130): `settle` turns what TDLib returned into each
/// message's outcome, waiting for the pending ones; `respond` turns a text
/// message's outcome into the tool's answer.
final class SendSettleTests: XCTestCase {
    private let chat: Int64 = 42

    // spec-example: telegram-all-lib / Settle mixes immediate, awaited and timed-out results
    func testSettleMixesImmediateAwaitedAndTimedOutResults() async throws {
        let waiter = SendResultWaiter()
        let start = Date()
        async let outcomes = SendSettle.settle(
            chatId: chat,
            messages: [(id: 201, state: SendState(nil)),
                       (id: 202, state: SendState(.messageSendingStatePending(MessageSendingStatePending(sendingId: 0)))),
                       (id: 203, state: SendState(.messageSendingStatePending(MessageSendingStatePending(sendingId: 0))))],
            waiter: waiter, timeout: .seconds(1))
        try await Task.sleep(for: .milliseconds(100))
        await waiter.record(.sent(messageId: 6002), for: SendKey(chatId: chat, messageId: 202))
        let got = await outcomes
        XCTAssertEqual(got, [.sent(messageId: 201), .sent(messageId: 6002), .unconfirmed])
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertGreaterThanOrEqual(elapsed, 0.9)
        XCTAssertLessThan(elapsed, 5)
    }

    func testAMessageReturnedFailedNeedsNoWait() async {
        let failed = SendState.failed(code: 400, message: "PEER_ID_INVALID")
        let got = await SendSettle.settle(chatId: chat, messages: [(id: 204, state: failed)],
                                          waiter: SendResultWaiter(), timeout: .seconds(30))
        XCTAssertEqual(got, [.failed(code: 400, message: "PEER_ID_INVALID")])
    }

    // spec-example: telegram-all-lib / Text send outcomes become answers
    func testTextSendOutcomesBecomeAnswers() throws {
        let pending: [String: Any] = ["id": Int64(101), "chat_id": chat, "text": "hi"]

        let sent = try SendSettle.respond(pending, outcome: .sent(messageId: 5001))
        XCTAssertEqual(sent["id"] as? Int64, 5001)
        XCTAssertEqual(sent["status"] as? String, "sent")
        XCTAssertEqual(sent["text"] as? String, "hi")
        XCTAssertNil(sent["note"])

        XCTAssertThrowsError(try SendSettle.respond(pending, outcome: .failed(code: 400, message: "PEER_ID_INVALID"))) { error in
            guard case .tdlibError(let code, let message)? = error as? TelegramAllLib.TDLibClient.TDError else {
                return XCTFail("expected a TDLib error, got \(error)")
            }
            XCTAssertEqual(code, 400)
            XCTAssertEqual(message, "PEER_ID_INVALID")
        }

        XCTAssertThrowsError(try SendSettle.respond(pending, outcome: .deleted)) { error in
            XCTAssertEqual(error as? SendResultError, .deletedBeforeSent)
            XCTAssertTrue(error.localizedDescription.contains("deleted before it was sent"), error.localizedDescription)
        }

        let unconfirmed = try SendSettle.respond(pending, outcome: .unconfirmed)
        XCTAssertEqual(unconfirmed["id"] as? Int64, 101)
        XCTAssertEqual(unconfirmed["status"] as? String, "unconfirmed")
        XCTAssertEqual(unconfirmed["note"] as? String, SendSettle.unconfirmedNote)
    }

    func testTheUnconfirmedNoteSaysToCheckBeforeSendingAgainOrEditing() {
        let note = SendSettle.unconfirmedNote.lowercased()
        for phrase in ["already have been sent", "id will change", "check the chat", "sending again", "editing"] {
            XCTAssertTrue(note.contains(phrase), phrase)
        }
    }
}
