import XCTest
import TDLibKit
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

    // spec-example: telegram-file-sending / Code 406 drops the failure message
    func testCode406DropsTheFailureMessage() {
        let key = SendKey(chatId: 42, messageId: 103)

        let fromUpdate406 = SendResultUpdate.read(updateFailed(code: 406, message: "SECRET_REASON"))
        XCTAssertEqual(fromUpdate406.map(\.key), [key])
        XCTAssertEqual(fromUpdate406.map(\.outcome), [.failed(code: 406, message: "")])

        XCTAssertEqual(TDLibClient.immediateOutcome(sendingState: failedState(code: 406, message: "SECRET_REASON"), messageId: 103),
                       .failed(code: 406, message: ""))

        let fromUpdate400 = SendResultUpdate.read(updateFailed(code: 400, message: "PEER_ID_INVALID"))
        XCTAssertEqual(fromUpdate400.map(\.outcome), [.failed(code: 400, message: "PEER_ID_INVALID")])
    }

    func testAReportShowsNoMessageForA406Failure() throws {
        let file = PlannedFile(index: 0, path: "/tmp/a.txt", resolvedPath: "/tmp/a.txt", form: .document, image: nil,
                               caption: nil, fallbackReason: nil)
        let report = SendReport.make(chatId: 42, files: [file], outcomes: [0: SendOutcome.failure(code: 406, message: "SECRET_REASON")])
        XCTAssertEqual(report.files.first?.error, SendReport.ErrorEntry(code: 406, message: ""))
    }
}
