import XCTest
@testable import TelegramAllLib

/// Results are reported per file (PsychQuant/che-msg#116), in input order,
/// with a count of each status; the groups after a refused one are not sent.
final class SendReportTests: XCTestCase {
    private func planned(_ index: Int, _ name: String, form: SentForm = .document,
                         fallback: PhotoFallbackReason? = nil) -> PlannedFile {
        PlannedFile(index: index, path: "/tmp/" + name, resolvedPath: "/tmp/" + name, form: form,
                    image: nil, caption: nil, fallbackReason: fallback)
    }

    // spec-example: telegram-file-sending / Mixed outcome report keeps input order
    func testMixedOutcomeReportKeepsInputOrder() throws {
        let files = [planned(0, "a.txt"), planned(1, "b.txt"), planned(2, "c.txt")]
        let report = SendReport.make(chatId: 42, files: files, outcomes: [
            0: .sent(messageId: 5001), 1: .failed(code: 400, message: "FILE_PARTS_INVALID"), 2: .sent(messageId: 5003),
        ])
        XCTAssertEqual(report.files.map(\.path), ["/tmp/a.txt", "/tmp/b.txt", "/tmp/c.txt"])
        XCTAssertEqual(report.files.map(\.status), ["sent", "failed", "sent"])
        XCTAssertEqual(report.files.map(\.messageId), [5001, nil, 5003])
        XCTAssertEqual(report.files[1].error, SendReport.ErrorEntry(code: 400, message: "FILE_PARTS_INVALID"))
        XCTAssertEqual(report.summary, SendReport.Summary(sent: 2, failed: 1, deleted: 0, unconfirmed: 0))

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(report.json().utf8)) as? [String: Any])
        XCTAssertEqual(json["chat_id"] as? Int, 42)
        XCTAssertEqual(json["summary"] as? [String: Int], ["sent": 2, "failed": 1, "deleted": 0, "unconfirmed": 0])
        let first = try XCTUnwrap((json["files"] as? [[String: Any]])?.first)
        XCTAssertEqual(first["sent_as"] as? String, "document")
        XCTAssertEqual(first["message_id"] as? Int, 5001)
        XCTAssertNil(first["error"])
        XCTAssertNil(first["fallback_reason"])
    }

    func testUnconfirmedAndFallbackFilesCarryTheirNotes() {
        let files = [planned(0, "big.jpg", form: .document, fallback: .size), planned(1, "slow.pdf")]
        let report = SendReport.make(chatId: 1, files: files, outcomes: [0: .sent(messageId: 9), 1: .unconfirmed])
        XCTAssertEqual(report.files[0].fallbackReason, "size")
        XCTAssertEqual(report.files[1].status, "unconfirmed")
        XCTAssertEqual(report.files[1].note, "still uploading or already sent; check the chat before sending again")
        XCTAssertEqual(report.summary, SendReport.Summary(sent: 1, failed: 0, deleted: 0, unconfirmed: 1))
    }

    func testTheGroupsAfterARefusedOneAreReportedAsNotSent() {
        let groups = [
            SendGroup(form: .document, files: [planned(0, "a"), planned(1, "b")], replyToMessageId: nil),
            SendGroup(form: .document, files: [planned(2, "c")], replyToMessageId: nil),
        ]
        let outcomes = SendReport.stopped(at: groups[...], .failed(code: 400, message: "MEDIA_EMPTY"))
        XCTAssertEqual(outcomes, [0: .failed(code: 400, message: "MEDIA_EMPTY"),
                                  1: .failed(code: 400, message: "MEDIA_EMPTY"),
                                  2: .failed(code: 0, message: "Not sent: sending stopped at an earlier file of this call.")])
    }
}
