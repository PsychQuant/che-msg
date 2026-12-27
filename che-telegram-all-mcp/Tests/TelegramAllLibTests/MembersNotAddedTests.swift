import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// TDLib reports a user it could not add to a group in a successful answer. Both tools dropped
/// that list, so a refused user looked like an added one (PsychQuant/che-msg#185).
final class MembersNotAddedTests: XCTestCase {
    private func notAdded(_ users: (id: Int64, premiumWouldAllow: Bool)...) -> FailedToAddMembers {
        FailedToAddMembers(failedToAddMembers: users.map {
            // The first flag is about sending an invite link, not about adding: it is set to the
            // opposite so that an answer that mixes them up fails.
            FailedToAddMember(premiumRequiredToSendMessages: !$0.premiumWouldAllow,
                              premiumWouldAllowInvite: $0.premiumWouldAllow, userId: $0.id)
        })
    }

    // spectra-scenario: telegram-all-lib / Adding one user to a group / answers to adding one user
    func testAUserThatWasNotAddedIsAnError() throws {
        XCTAssertNoThrow(try MembersNotAdded.check(notAdded(), chatId: -5012))

        let refused = "User 1002 was not added to chat -5012. Telegram gives no reason; "
            + "the user's privacy settings may not allow it."
        for (premium, expected) in [
            (false, refused),
            (true, refused + " A Telegram Premium subscription would have allowed it."),
        ] {
            XCTAssertThrowsError(try MembersNotAdded.check(notAdded((1002, premium)), chatId: -5012)) {
                XCTAssertEqual($0.localizedDescription, expected)
            }
        }
        // Error results are cut after 256 characters; the longest ids still fit.
        XCTAssertThrowsError(try MembersNotAdded.check(notAdded((1_099_511_627_775, true)), chatId: -1_997_852_516_352)) {
            XCTAssertLessThanOrEqual($0.localizedDescription.count, 256)
        }
    }

    // spectra-scenario: telegram-all-lib / Creating a group with several users / answers to creating a group
    func testANewGroupListsTheUsersThatWereNotAdded() async throws {
        let chat: [String: Any] = ["id": Int64(-5012), "title": "Trip"]
        let read = await CreatedGroup.fields(chatId: -5012) { chat }
        XCTAssertEqual(try JSONOutput.string(MembersNotAdded.list(notAdded(), in: read)), #"{"id":-5012,"title":"Trip"}"#)
        XCTAssertEqual(
            try JSONOutput.string(MembersNotAdded.list(notAdded((1003, true), (1002, false)), in: read)),
            #"{"id":-5012,"not_added":[{"premium_would_allow":true,"user_id":1003},"#
                + #"{"premium_would_allow":false,"user_id":1002}],"title":"Trip"}"#)

        // A group that could not be read back (#172) lists them as well.
        let unread = await CreatedGroup.fields(chatId: -5012) {
            throw TDLibClient.TDError.tdlibError(code: 500, message: "Request aborted")
        }
        let answer = MembersNotAdded.list(notAdded((1002, false)), in: unread)
        XCTAssertEqual(Set(answer.keys), ["id", "note", "not_added"])
        XCTAssertEqual(answer["id"] as? Int64, -5012)
        XCTAssertEqual(answer["note"] as? String, unread["note"] as? String)
        XCTAssertEqual(try JSONOutput.string(try XCTUnwrap(answer["not_added"])),
                       #"[{"premium_would_allow":false,"user_id":1002}]"#)
    }

    /// A `TDLibClient` needs a TDLib session, so that both methods pass TDLib's list on can only be
    /// read in the source.
    func testBothMethodsUseTDLibsList() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TelegramAllLib/TDLibClient.swift"), encoding: .utf8)
        func method(_ name: String) throws -> String {
            try XCTUnwrap(source.components(separatedBy: "\n    public func ").first { $0.hasPrefix(name + "(") })
        }
        let add = try method("addChatMember")
        XCTAssertTrue(add.contains("let notAdded = try await tdlibCall { try await openClient.addChatMember("))
        XCTAssertTrue(add.contains("\n        try MembersNotAdded.check(notAdded, chatId: chatId)\n        return "))
        XCTAssertTrue(try method("createGroup").contains(
            "\n        return try toJSON(MembersNotAdded.list(created.failedToAddMembers, in: group), afterChange: true)\n"))
    }
}
