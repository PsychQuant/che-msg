import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// TDLib requires the message of an error with code 406 not to be shown
/// (PsychQuant/che-msg#130). `tdlibCall` already drops it for refused requests;
/// a send failure that arrives as an update, or a message TDLib returns already
/// failed, must drop it too.
final class SendFailure406Tests: XCTestCase {
    private func failedState(code: Int, message: String) -> MessageSendingState {
        .messageSendingStateFailed(MessageSendingStateFailed(
            canRetry: false, error: TDLibKit.Error(code: code, message: message),
            needAnotherReplyQuote: false, needAnotherSender: false, needDropReply: false,
            requiredPaidMessageStarCount: 0, retryAfter: 0))
    }

    private func updateFailed(code: Int, message: String) -> Data {
        Data(#"{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"id":103,"chat_id":42},"error":{"@type":"error","code":\#(code),"message":"\#(message)"}}"#.utf8)
    }

    /// The error the per-file report shows for a file whose message TDLib returned as
    /// `state`, with `update` arriving afterwards.
    private func reportedError(state: MessageSendingState, update: Data? = nil) async -> SendReport.ErrorEntry? {
        let waiter = SendResultWaiter()
        for result in update.map(SendResultUpdate.read) ?? [] { waiter.record(result.outcome, for: result.key) }
        let outcomes = await SendSettle.settle(
            messages: [(SendKey(chatId: 42, messageId: 103), SendState(state))], waiter: waiter, timeout: .milliseconds(50))
        let file = PlannedFile(index: 0, path: "/tmp/a.txt", resolvedPath: "/tmp/a.txt", form: .document, image: nil,
                               caption: nil, fallbackReason: nil)
        let entry = SendReport.make(chatId: 42, files: [file], outcomes: [0: outcomes[0]]).files.first
        XCTAssertEqual(entry?.status, "failed")
        return entry?.error
    }

    // spec-example: telegram-file-sending / Code 406 drops the failure message
    func testCode406DropsTheFailureMessage() async {
        let pending = MessageSendingState.messageSendingStatePending(MessageSendingStatePending(sendingId: 0))
        let update406 = await reportedError(state: pending, update: updateFailed(code: 406, message: "SECRET_REASON"))
        XCTAssertEqual(update406, SendReport.ErrorEntry(code: 406, message: ""))
        let returned406 = await reportedError(state: failedState(code: 406, message: "SECRET_REASON"))
        XCTAssertEqual(returned406, SendReport.ErrorEntry(code: 406, message: ""))
        let update400 = await reportedError(state: pending, update: updateFailed(code: 400, message: "PEER_ID_INVALID"))
        XCTAssertEqual(update400, SendReport.ErrorEntry(code: 400, message: "PEER_ID_INVALID"))
    }
}
