import XCTest
@testable import TelegramAllLib

/// `create_group` creates the group and then reads it back. When only the reading fails, the
/// answer has to say that the group exists, or the caller creates it a second time
/// (PsychQuant/che-msg#172).
final class CreatedGroupTests: XCTestCase {
    private typealias TDError = TDLibClient.TDError
    private let created = "The group was created, and id is its chat id. "
        + "Do not create it again: that makes a second group. Only reading its details back failed: "

    // spectra-scenario: telegram-all-lib / Reading the new group back fails / read-back results
    func testAFailedReadStillAnswersWithTheChatId() async throws {
        let chat: [String: Any] = ["id": Int64(-5012), "title": "Trip"]
        let read = await CreatedGroup.fields(chatId: -5012) { chat }
        XCTAssertEqual(try JSONOutput.string(read), #"{"id":-5012,"title":"Trip"}"#)

        let closed = try XCTUnwrap(TDError.sessionClosed.errorDescription)
        let failures: [(error: Error, reason: String)] = [
            (TDError.tdlibError(code: 500, message: "Request aborted"), "TDLib error 500: Request aborted"),
            (TDError.tdlibError(code: 406, message: ""), "TDLib error 406: "),
            (TDError.sessionClosed, closed),
        ]
        for (error, reason) in failures {
            let answer = await CreatedGroup.fields(chatId: -5012) { throw error }
            XCTAssertEqual(answer["id"] as? Int64, -5012, reason)
            XCTAssertEqual(answer["note"] as? String, created + reason)
            XCTAssertEqual(answer.count, 2, "nothing that was not read: \(answer.keys)")
        }
    }

    /// A `TDLibClient` needs a TDLib session, so that `createGroup` reads the group back this way
    /// can only be read in the source.
    func testCreateGroupReadsTheGroupBackThisWay() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TelegramAllLib/TDLibClient.swift"), encoding: .utf8)
        let method = try XCTUnwrap(source.components(separatedBy: "\n    public func ").first { $0.hasPrefix("createGroup(") })
        let steps = method.components(separatedBy: "openClient.")
        XCTAssertEqual(steps.count, 3, "one request that creates the group and one that reads it")
        XCTAssertTrue(steps[1].hasPrefix("createNewBasicGroupChat("))
        XCTAssertTrue(steps[1].contains("CreatedGroup.fields(chatId: created.chatId) {"))
        XCTAssertTrue(steps[2].hasPrefix("getChat(chatId: created.chatId)"))
    }
}
