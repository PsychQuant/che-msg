import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// The shared send-result step of text, forwarded and file messages
/// (PsychQuant/che-msg#130): `settle` turns what TDLib returned into each
/// message's outcome, waiting for the pending ones; `respond` turns a text
/// message's outcome into the tool's answer.
final class SendSettleTests: XCTestCase {
    private let chat: Int64 = 42
    private func key(_ id: Int64) -> SendKey { SendKey(chatId: chat, messageId: id) }

    // spec-example: telegram-all-lib / Settle mixes immediate, awaited and timed-out results
    func testSettleMixesImmediateAwaitedAndTimedOutResults() async throws {
        let waiter = SendResultWaiter()
        // Recorded before the wait: recorded beside it, the result races with the timeout
        // on a busy machine. `SendResultWaiterTests` covers a result that arrives later.
        waiter.record(.sent(messageId: 6002), for: key(202))
        let start = ContinuousClock.now
        let got = await SendSettle.settle(
            messages: [(key(201), SendState(nil)),
                       (key(202), SendState(.messageSendingStatePending(MessageSendingStatePending(sendingId: 0)))),
                       (key(203), SendState(.messageSendingStatePending(MessageSendingStatePending(sendingId: 0))))],
            waiter: waiter, timeout: .seconds(1))
        XCTAssertEqual(got, [.sent(messageId: 201), .sent(messageId: 6002), .unconfirmed])
        // Message 203 is waited for until the timeout.
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, .milliseconds(900))
    }

    /// The client of the sync process that left must not keep the call for up to 1800 seconds (#216).
    // spectra-scenario: telegram-all-lib / A cancelled call stops waiting for the result / cancelled while it waits and before
    func testACancelledCallStopsWaiting() async throws {
        for before in [false, true] {
            let waiter = SendResultWaiter(), start = ContinuousClock.now
            let messages = [(key: key(301), state: SendState(.messageSendingStatePending(MessageSendingStatePending(sendingId: 0))))]
            let call = Task {
                if before { withUnsafeCurrentTask { $0?.cancel() } }
                return await SendSettle.settle(messages: messages, waiter: waiter, timeout: .seconds(10))
            }
            while !before, waiter.waitingCount == 0, ContinuousClock.now - start < .seconds(5) { try await Task.sleep(for: .milliseconds(5)) }
            call.cancel()
            let outcomes = await call.value
            XCTAssertEqual(outcomes, [.unconfirmed])
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(8), "cancelled before: \(before)")
            XCTAssertEqual(waiter.waitingCount, 0)
        }
    }

    func testAMessageReturnedFailedNeedsNoWait() async {
        let failed = SendState.failed(code: 400, message: "PEER_ID_INVALID")
        let got = await SendSettle.settle(messages: [(key(204), failed)],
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
