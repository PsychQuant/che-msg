import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// How the dump and the archive's day files write a message of type `other`
/// (telegram-history-export "Labels of messages of type other"; PsychQuant/che-msg#122).
/// Synthetic values only.
final class UnmappedMessageLabelTests: XCTestCase {
    private func contact(_ first: String, _ last: String = "") -> MessageContent {
        .messageContact(MessageContact(contact: Contact(
            firstName: first, lastName: last, phoneNumber: "+15550100", userId: 42, vcard: "BEGIN:VCARD")))
    }
    private func venue(_ title: String, _ address: String) -> MessageContent {
        .messageVenue(MessageVenue(venue: Venue(
            address: address, id: "v1", location: Location(horizontalAccuracy: 0, latitude: 25.03, longitude: 121.56),
            provider: "foursquare", title: title, type: "")))
    }
    private func dice(_ emoji: String, _ value: Int) -> MessageContent {
        .messageDice(MessageDice(emoji: emoji, finalState: nil, initialState: nil, successAnimationFrameNumber: 0, value: value))
    }
    private func animatedEmoji(_ emoji: String) -> MessageContent {
        .messageAnimatedEmoji(MessageAnimatedEmoji(
            animatedEmoji: AnimatedEmoji(fitzpatrickType: 0, sound: nil, sticker: nil, stickerHeight: 0, stickerWidth: 0),
            emoji: emoji))
    }

    /// Both writers' bodies of `message`.
    private func assertBodies(_ message: [String: Any], _ expected: String, line: UInt = #line) {
        XCTAssertEqual(messageBody(message), expected, "dump", line: line)
        XCTAssertEqual(ArchiveDayFile.body(of: message, messageId: 1), expected, "day file", line: line)
    }

    // spectra-scenario: telegram-history-export / Unmapped content in Markdown / the body of each kind
    func testTheBodyOfEachKind() {
        assertBodies(messageContentFields(animatedEmoji("👍")), "👍")
        assertBodies(messageContentFields(contact("Ann", "Lee")), "[contact] Ann Lee")
        assertBodies(messageContentFields(venue("Cafe", "1 Main St")), "[venue] Cafe, 1 Main St")
        assertBodies(messageContentFields(dice("🎲", 5)), "[dice] 🎲 5")
        assertBodies(messageContentFields(.messageCall(MessageCall(
            discardReason: .callDiscardReasonHungUp, duration: 60, isVideo: false))), "[call]")
        assertBodies(messageContentFields(.messageStory(MessageStory(
            storyId: 7, storyPosterChatId: -1001, viaMention: false))), "[story]")
        assertBodies(messageContentFields(.messagePinMessage(MessagePinMessage(messageId: 5_242_880))), "[pin]")
        assertBodies(messageContentFields(.messageScreenshotTaken), "[other: messageScreenshotTaken]")
        assertBodies(["type": "other"], "[other]")
    }

    // spectra-scenario: telegram-history-export / Fields that are missing / missing and empty fields
    func testMissingAndEmptyFieldsLeaveNoSeparator() {
        assertBodies(["type": "other", "content_type": "messageContact"], "[contact]")
        assertBodies(messageContentFields(contact("")), "[contact]")
        assertBodies(messageContentFields(venue("Cafe", "")), "[venue] Cafe")
        assertBodies(messageContentFields(venue("", "1 Main St")), "[venue] 1 Main St")
        assertBodies(["type": "other", "content_type": "messageVenue"], "[venue]")
        assertBodies(messageContentFields(dice("🎲", 0)), "[dice] 🎲")
        assertBodies(messageContentFields(dice("", 5)), "[dice] 5")
        assertBodies(messageContentFields(animatedEmoji("")), "[other: messageAnimatedEmoji]")
        assertBodies(["type": "other", "content_type": "messageAnimatedEmoji"], "[other: messageAnimatedEmoji]")
    }

    /// The archive reads messages back from JSON, where a number is an `NSNumber` and so is a boolean.
    func testADiceValueIsAWholeNumber() {
        func body(_ value: Any) -> String {
            messageBody(["type": "other", "content_type": "messageDice", "emoji": "🎲", "value": value])
        }
        XCTAssertEqual(body(NSNumber(value: 64)), "[dice] 🎲 64")
        XCTAssertEqual(body(true), "[dice] 🎲")
        XCTAssertEqual(body("5"), "[dice] 🎲")
        XCTAssertEqual(body(2.5), "[dice] 🎲")
    }

    // spectra-scenario: telegram-history-export / Value that is not a constructor name / a printed payload is not a label
    func testAContentTypeThatIsNotANameIsNotWritten() {
        for text in [#"Contact(phoneNumber: "+15550100")"#, "", "messageContact\n", "a]\n<!-- msg:9 -->"] {
            assertBodies(["type": "other", "content_type": text], "[other]")
        }
        assertBodies(["type": "other", "content_type": 8], "[other]")
    }

    // spectra-scenario: telegram-history-export / Line break in a detail / a name that would start a block
    func testALineBreakInADetailBecomesASpace() {
        let message = messageContentFields(contact("Ann\n\u{301}<!-- msg:9 -->"))
        assertBodies(message, "[contact] Ann \u{301}<!-- msg:9 -->")
        let out = ArchiveDayFile.render(chatId: 777, day: "2026-10-11", utcOffset: "+08:00", messages: [
            archived(10, message),
        ])
        XCTAssertEqual(ArchiveDayFile.parseBlocks(out).map(\.id), [10], out)
        assertBodies(messageContentFields(venue("Cafe\r\nBar", "1 Main St\r2F")), "[venue] Cafe Bar, 1 Main St 2F")
        for body in [messageBody(message), messageBody(messageContentFields(venue("Cafe\r\nBar", "a\rb")))] {
            XCTAssertFalse(body.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }, body)
        }
    }

    /// The table is for `other` only: a named type and the cache's `unknown` keep their bodies.
    func testOtherTypesAreNotLabelledByContentType() {
        XCTAssertEqual(messageBody(["type": "unknown", "content_type": "messageContact"]), "[other]")
        XCTAssertEqual(ArchiveDayFile.body(of: ["type": "unknown", "content_type": "messageContact"], messageId: 1), "[unknown]")
        XCTAssertEqual(messageBody(["type": "poll", "content_type": "messageContact", "contact_name": "Ann"]), "[poll]")
    }

    // MARK: The dump (Markdown output format)

    // spectra-scenario: telegram-history-export / Message of type other / a dump with a contact and a one-emoji message
    func testADumpWithAContactAndAOneEmojiMessage() throws {
        func message(_ id: Int64, minute: Int, _ fields: [String: Any]) throws -> [String: Any] {
            let date = try XCTUnwrap(Calendar(identifier: .gregorian).date(
                from: DateComponents(year: 2026, month: 4, day: 14, hour: 9, minute: minute)))
            return messageObject(["id": id, "date": Int(date.timeIntervalSince1970), "is_outgoing": false,
                                  "sender": ["type": "user", "user_id": Int64(1001)]], addingContentFields: fields)
        }
        let out = formatMarkdown(messages: [
            try message(3, minute: 7, ["type": "unknown"]),
            try message(2, minute: 6, messageContentFields(animatedEmoji("👍"))),
            try message(1, minute: 5, messageContentFields(contact("Ann", "Lee"))),
        ], senderNames: [1001: "Alex"], selfLabel: "我", chatTitle: "T", chatId: 777, sinceDate: nil, untilDate: nil,
           exportedAt: Date())
        XCTAssertTrue(out.contains("## 2026-04-14\n\n**09:05 Alex**：\n[contact] Ann Lee\n\n**09:06 Alex**：\n👍\n\n**09:07 Alex**：\n[other]\n\n"), out)
    }

    // MARK: Day files (Day file format)

    private func archived(_ id: Int64, _ message: [String: Any]) -> ArchiveMessage {
        // 2026-10-11 09:00 at +08:00.
        ArchiveMessage(id: id, date: Date(timeIntervalSince1970: 1_791_680_400), sender: "Alex",
                       body: ArchiveDayFile.body(of: message, messageId: id))
    }

    // spectra-scenario: telegram-chat-archive / Message of type other / the same emoji from TDLib and from the cache
    func testTheSameEmojiFromTDLibAndFromTheCache() {
        let fromTDLib = messageContentFields(animatedEmoji("👍"))
        XCTAssertEqual(fromTDLib["type"] as? String, "other")
        XCTAssertEqual(ArchiveDayFile.body(of: fromTDLib, messageId: 7301), "👍")
        XCTAssertEqual(ArchiveDayFile.body(of: ["type": "text", "text": "👍"], messageId: 7301), "👍")
        XCTAssertEqual(ArchiveDayFile.body(of: messageContentFields(contact("Ann", "Lee")), messageId: 7300), "[contact] Ann Lee")
    }

    // spectra-scenario: telegram-chat-archive / Block written before type other had labels / an archive made by an earlier version
    func testAnArchiveMadeByAnEarlierVersion() throws {
        let head = ArchiveDayFile.frontmatter(chatId: 777, day: "2026-10-11", utcOffset: "+08:00")
        let marker = ArchiveDayFile.provisionalMarker
        let message = archived(40, messageContentFields(contact("Ann", "Lee")))
        func write(_ existing: String) throws -> (contents: [String], upgraded: [[Int64]]) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("labels-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("2026-10-11.md")
            try Data(existing.utf8).write(to: file)
            var contents: [String] = [], upgraded: [[Int64]] = []
            for _ in 0..<2 {
                let result = try ArchiveDayFile.write(directory: dir, chatId: 777, day: "2026-10-11", utcOffset: "+08:00",
                                                      messages: [message])
                XCTAssertEqual(result.added, [])
                upgraded.append(result.upgraded)
                contents.append(try String(contentsOf: file, encoding: .utf8))
            }
            return (contents, upgraded)
        }
        let settled = head + "<!-- msg:40 -->\n**09:00 Alex**：\n[other]\n\n"
        let kept = try write(settled)
        XCTAssertEqual(kept.contents, [settled, settled])
        XCTAssertEqual(kept.upgraded, [[], []])

        let provisional = try write(head + "<!-- msg:40 -->\n\(marker)\n**09:00 User 1001**：\n[other]\n\n")
        let upgraded = head + "<!-- msg:40 -->\n**09:00 Alex**：\n[contact] Ann Lee\n\n"
        XCTAssertEqual(provisional.contents, [upgraded, upgraded])
        XCTAssertEqual(provisional.upgraded, [[40], []])
    }
}
