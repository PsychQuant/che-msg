import CTDLibSQLite
import XCTest
@testable import TelegramAllLib

/// `content_type` of the 12 internal content types TDLib turns into more than one constructor
/// (telegram-local-reader, "Names of content types that depend on the stored record";
/// PsychQuant/che-msg#137).
///
/// The records are synthetic. Their layout and the expected names are read from TDLib cb863c16
/// (1.8.60): `parse` and `get_message_content_object` in `td/telegram/MessageContent.cpp`,
/// `ForumTopicEditedData.hpp`, `SharedDialog.hpp`, `Photo.hpp` and `Version.h`.
final class LocalReaderStoredRecordTypeTests: XCTestCase {

    private static let secretChat: Int64 = -1_999_999_999_999
    private static let channel: Int64 = -1_000_000_000_777

    /// A message record of `version` whose content is `type` followed by `content`.
    static func record(_ type: Int32, _ content: [UInt8], id: Int64 = 5_242_880, version: Int32 = 57) -> [UInt8] {
        var w = TLWriter()
        w.int32(version); w.uint32(flags(10))
        w.int64(id); w.int64(1001); w.int32(1_760_000_000)
        w.int32(type)
        return w.bytes + content
    }

    private static func bytes(_ write: (inout TLWriter) -> Void) -> [UInt8] {
        var w = TLWriter()
        write(&w)
        return w.bytes
    }

    private static func word(_ value: UInt32) -> [UInt8] { bytes { $0.uint32(value) } }

    /// `Photo`: flags, id, date, no sizes.
    private static func photo(_ id: Int64, flags word: UInt32 = 0) -> [UInt8] {
        bytes { $0.uint32(word); $0.int64(id); $0.int32(1_760_000_000); $0.int32(0) }
    }

    /// `MessageRequestedDialog`: flags, one id or a vector of them, button id.
    private static func requested(_ ids: [Int64], count: Int32? = nil, flags extra: UInt32 = 0) -> [UInt8] {
        let one = ids.count == 1 && count == nil
        return bytes { w in
            w.uint32((one ? 1 : 0) | extra)
            if !one { w.int32(count ?? Int32(ids.count)) }
            ids.forEach { w.int64($0) }
            w.int32(3)
        }
    }

    /// `MessageDialogShared`: flags, a vector of `SharedDialog` (flags, id, first name), button id.
    private static func shared(_ ids: [Int64], count: Int32? = nil, name: String? = "Ann",
                               flags word: UInt32 = 0, entryFlags: UInt32 = 0) -> [UInt8] {
        bytes { w in
            w.uint32(word)
            w.int32(count ?? Int32(ids.count))
            for id in ids {
                w.uint32((name == nil ? 0 : 1) | entryFlags); w.int64(id)
                if let name { w.string(name) }
            }
            w.int32(3)
        }
    }

    private func decoded(_ type: Int32, _ content: [UInt8], version: Int32 = 57,
                         isBroadcastChannel: Bool? = false) -> LocalMessage {
        TDLibMessageDecoder.message(chatId: 777, messageId: 5_242_880, senderColumn: 1001,
                                    data: Self.record(type, content, version: version),
                                    isBroadcastChannel: { isBroadcastChannel })
    }

    /// The `content_type` of the record, which is of type `other` with its date and sender either way.
    private func name(_ type: Int32, _ content: [UInt8], version: Int32 = 57,
                      file: StaticString = #filePath, line: UInt = #line) -> String? {
        let message = decoded(type, content, version: version)
        XCTAssertEqual(message.type, .other, file: file, line: line)
        XCTAssertEqual(message.date, 1_760_000_000, file: file, line: line)
        XCTAssertEqual(message.sender, .user(1001), file: file, line: line)
        XCTAssertNil(message.text, file: file, line: line)
        return message.contentType
    }

    // MARK: Type decided by its flag word

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / joining by link or by request
    func testJoiningByLinkOrByRequest() {
        XCTAssertEqual(name(17, Self.word(0)), "messageChatJoinByLink")
        XCTAssertEqual(name(17, Self.word(1)), "messageChatJoinByRequest")
        XCTAssertEqual(name(17, Self.word(1), version: 34), "messageChatJoinByRequest")
        XCTAssertEqual(name(17, [], version: 33), "messageChatJoinByLink")
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / a payment
    func testAPayment() {
        XCTAssertEqual(name(30, Self.word(flags(6))), "messagePaymentSuccessful")
        XCTAssertEqual(name(30, Self.word(flags(6, 3))), "messagePaymentSuccessfulBot")
        XCTAssertEqual(name(30, Self.word(flags(6, 4))), "messagePaymentSuccessfulBot")
        XCTAssertEqual(name(30, Self.word(flags(3))), "messageUnsupported")
        XCTAssertEqual(name(30, Self.word(flags(0, 1, 2, 5, 6, 7, 8, 9, 10))), "messagePaymentSuccessful",
                       "the other defined bits do not decide")
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / a dice and a stake dice
    func testADiceAndAStakeDice() {
        let dice = Self.bytes { $0.string("🎲"); $0.int32(5) }
        XCTAssertEqual(name(41, Self.word(0) + dice), "messageDice")
        XCTAssertEqual(name(41, Self.word(1) + dice), "messageStakeDice")
        XCTAssertEqual(name(41, Self.word(flags(1, 2, 3, 4)) + dice), "messageDice")
        // Read as a flag word, the emoji of an older record would have undefined bits.
        XCTAssertEqual(name(41, dice, version: 56), "messageDice")
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / a video chat
    func testAVideoChat() {
        XCTAssertEqual(name(43, Self.word(0)), "messageVideoChatStarted")
        XCTAssertEqual(name(43, Self.word(flags(1))), "messageVideoChatScheduled")
        XCTAssertEqual(name(43, Self.word(flags(0))), "messageVideoChatEnded")
        XCTAssertEqual(name(43, Self.word(flags(0, 1))), "messageVideoChatEnded")
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / an edited forum topic
    func testAnEditedForumTopic() {
        XCTAssertEqual(name(50, Self.word(flags(0, 4))), "messageForumTopicEdited")
        XCTAssertEqual(name(50, Self.word(flags(3))), "messageForumTopicEdited")
        XCTAssertEqual(name(50, Self.word(flags(1, 2))), "messageForumTopicIsClosedToggled")
        XCTAssertEqual(name(50, Self.word(flags(1))), "messageForumTopicIsClosedToggled")
        XCTAssertEqual(name(50, Self.word(flags(0, 1))), "messageForumTopicIsClosedToggled")
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / a topic hidden or shown is not named
    func testATopicHiddenOrShownIsNotNamed() {
        XCTAssertNil(name(50, Self.word(0)))
        XCTAssertNil(name(50, Self.word(flags(5))))
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / an upgraded gift
    func testAnUpgradedGift() {
        XCTAssertEqual(name(72, Self.word(flags(3))), "messageUpgradedGift")
        XCTAssertEqual(name(72, Self.word(flags(3, 6))), "messageRefundedUpgradedGift")
        XCTAssertEqual(name(72, Self.word(flags(18))), "messageUpgradedGift")
    }

    // spectra-scenario: telegram-local-reader / Type decided by its flag word / a suggested post
    func testASuggestedPost() {
        XCTAssertEqual(name(82, Self.word(flags(0))), "messageSuggestedPostApproved")
        XCTAssertEqual(name(82, Self.word(flags(4))), "messageSuggestedPostDeclined")
        XCTAssertEqual(name(82, Self.word(flags(5))), "messageSuggestedPostApprovalFailed")
        XCTAssertEqual(name(82, Self.word(flags(4, 5))), "messageSuggestedPostApprovalFailed")
    }

    // MARK: Type decided by a field after its flag word

    // spectra-scenario: telegram-local-reader / Type decided by a field after its flag word / a changed chat photo
    func testAChangedChatPhoto() {
        XCTAssertEqual(name(13, Self.photo(7)), "messageChatChangePhoto")
        XCTAssertEqual(name(13, Self.photo(0)), "messageChatChangePhoto")
        XCTAssertEqual(name(13, Self.photo(-2)), "messageUnsupported")
    }

    // spectra-scenario: telegram-local-reader / Type decided by a field after its flag word / a suggested profile photo
    func testASuggestedProfilePhoto() {
        XCTAssertEqual(name(51, Self.photo(7, flags: flags(0, 1, 2, 3))), "messageSuggestProfilePhoto")
        XCTAssertEqual(name(51, Self.photo(-2)), "messageUnsupported")
    }

    // spectra-scenario: telegram-local-reader / Type decided by a field after its flag word / chats shared by a request button
    func testChatsSharedByARequestButton() {
        let expected: [([Int64], String?)] = [
            ([1001], "messageUsersShared"), ([-555], "messageChatShared"), ([Self.channel], "messageChatShared"),
            ([0], "messageUnsupported"), ([Self.secretChat], nil), ([], "messageUnsupported"),
            ([1001, 1002], "messageUsersShared"), ([-555, 1001], "messageUnsupported"),
            ([Self.secretChat, 1001], "messageUnsupported"),
        ]
        for (ids, contentType) in expected {
            XCTAssertEqual(name(53, Self.requested(ids)), contentType, "\(ids)")
        }
        XCTAssertEqual(name(53, Self.requested([1001]), version: 52), "messageUsersShared")
        XCTAssertEqual(name(53, Self.bytes { $0.int64(1001); $0.int32(3) }, version: 51), "messageUsersShared")
    }

    // spectra-scenario: telegram-local-reader / Type decided by a field after its flag word / chats shared with their names
    func testChatsSharedWithTheirNames() {
        let expected: [([Int64], String?)] = [
            ([], "messageUnsupported"), ([1001], "messageUsersShared"), ([-555], "messageChatShared"),
            ([0], "messageUnsupported"), ([Self.secretChat], nil), ([1001, 1002], "messageUsersShared"),
        ]
        for (ids, contentType) in expected {
            XCTAssertEqual(name(66, Self.shared(ids)), contentType, "\(ids)")
        }
    }

    // MARK: Record that does not say

    /// For each type a version 57 record that has a name, the length of what the reader needs of
    /// its content, and how many flag bits TDLib defines.
    private static let named: [(type: Int32, content: [UInt8], needed: Int, bits: UInt32)] = [
        (13, photo(7), 12, 4), (17, word(1), 4, 1), (30, word(flags(6)), 4, 11), (41, word(0), 4, 5),
        (43, word(0), 4, 2), (50, word(flags(1)), 4, 6), (51, photo(7), 12, 4), (53, requested([1001]), 12, 1),
        (66, shared([1001]), 20, 0), (72, word(0), 4, 19), (74, word(0) + bytes { $0.int64(5) }, 4, 1),
        (82, word(0), 4, 6),
    ]

    // spectra-scenario: telegram-local-reader / Record that does not say / a record cut short
    func testARecordCutShort() {
        XCTAssertEqual(Set(Self.named.map(\.type)), LocalReaderContentTypeTests.payloadDependent)
        for (type, content, needed, _) in Self.named {
            XCTAssertNotNil(name(type, Array(content.prefix(needed))), "type \(type)")
            for length in 0..<needed {
                XCTAssertNil(name(type, Array(content.prefix(length))), "type \(type), \(length) bytes")
            }
        }
        let two = Self.requested([1001, 1002])
        XCTAssertNotNil(name(53, Array(two.prefix(24))))
        for length in 0..<24 { XCTAssertNil(name(53, Array(two.prefix(length))), "\(length) bytes") }
        for count: Int32 in [-1, .min, 3, .max] {
            XCTAssertNil(name(53, Self.requested([1001, 1002], count: count)), "count \(count)")
            XCTAssertNil(name(66, Self.shared([1001, 1002], count: count, name: nil)), "count \(count)")
        }
    }

    // spectra-scenario: telegram-local-reader / Record that does not say / an undefined flag bit
    func testAnUndefinedFlagBit() {
        for (type, content, _, bits) in Self.named {
            for bit in [bits, 31] {
                var changed = content
                changed[Int(bit / 8)] |= 1 << UInt8(bit % 8)
                XCTAssertNil(name(type, changed), "type \(type), bit \(bit)")
            }
        }
        XCTAssertEqual(name(66, Self.shared([1001], entryFlags: flags(1, 2, 3))), "messageUsersShared")
        XCTAssertNil(name(66, Self.shared([1001], entryFlags: flags(4))))
    }

    // MARK: Paid message price goes by the chat

    /// A copy of the fixture cache; `fill` writes to it.
    private func reader(_ fill: (OpaquePointer?) -> Void) throws -> LocalTDLibReader {
        let dir = try LocalReaderFixture.copy(for: self)
        let db = try LocalReaderFixture.openAsWriter(dir)
        defer { tdsqlite3_close(db) }
        fill(db)
        return LocalTDLibReader(directory: dir.path)
    }

    private static let price = record(74, word(1) + bytes { $0.int64(5) })

    // spectra-scenario: telegram-local-reader / Paid message price goes by the chat / a paid message price in each kind of chat
    func testAPaidMessagePriceInEachKindOfChat() throws {
        let (broadcast, supergroup, missing) = (Self.channel, Self.channel - 1, Self.channel - 2)
        let reader = try reader { db in
            LocalReaderFixture.putCommon(db, "ch777", LocalReaderRecords.channel("News", megagroup: false))
            LocalReaderFixture.putCommon(db, "ch778", LocalReaderRecords.channel("Team", megagroup: true))
            for chat in [broadcast, supergroup, 777, missing] {
                LocalReaderFixture.putMessage(db, chat: chat, id: 5_242_880, sender: 1001, data: Self.price)
            }
        }
        func contentType(_ chat: Int64) throws -> String? {
            let json = try reader.getChatHistory(chatId: chat).json
            let messages = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
            XCTAssertEqual(messages.count, 1)
            XCTAssertEqual(messages.first?["type"] as? String, "other")
            return messages.first?["content_type"] as? String
        }
        XCTAssertEqual(try contentType(broadcast), "messageDirectMessagePriceChanged")
        XCTAssertEqual(try contentType(supergroup), "messagePaidMessagePriceChanged")
        XCTAssertEqual(try contentType(777), "messagePaidMessagePriceChanged")
        XCTAssertNil(try contentType(missing))
    }

    /// The chat is asked for only by a readable `PaidMessagesPrice` record.
    func testTheChatIsAskedForOnlyByAPaidMessagePrice() {
        var asked: [Int32] = []
        for type: Int32 in 1...85 {
            let content = Self.named.first { $0.type == type }?.content ?? []
            _ = TDLibMessageDecoder.message(chatId: 777, messageId: 5_242_880, senderColumn: 1001,
                                            data: Self.record(type, content),
                                            isBroadcastChannel: { asked.append(type); return true })
        }
        XCTAssertEqual(asked, [74])
    }

    /// One open cache reads a channel's record once: a later change to it is not seen.
    func testTheKindOfAChannelIsReadOnce() throws {
        let dir = try LocalReaderFixture.copy(for: self)
        let db = try LocalReaderFixture.openAsWriter(dir)
        defer { tdsqlite3_close(db) }
        LocalReaderFixture.putCommon(db, "ch777", LocalReaderRecords.channel("News", megagroup: false))
        let cache = try TDLibCacheDatabase(directory: dir.path)
        XCTAssertEqual(try cache.isBroadcastChannel(chatId: Self.channel), true)
        XCTAssertNil(try cache.isBroadcastChannel(chatId: Self.channel - 1))
        LocalReaderFixture.exec(db, "DELETE FROM common")
        LocalReaderFixture.putCommon(db, "ch778", LocalReaderRecords.channel("Team", megagroup: true))
        XCTAssertNil(try cache.commonRecord("ch777"), "the change is visible to this connection")
        XCTAssertNotNil(try cache.commonRecord("ch778"))
        XCTAssertEqual(try cache.isBroadcastChannel(chatId: Self.channel), true)
        XCTAssertNil(try cache.isBroadcastChannel(chatId: Self.channel - 1), "a missing record is remembered too")
        for chat: Int64 in [777, -555, Self.secretChat] {
            XCTAssertEqual(try cache.isBroadcastChannel(chatId: chat), false, "\(chat)")
        }
    }

    /// A database error while looking up the chat fails the read; it is not taken for a missing record.
    func testALookupErrorFailsTheRead() throws {
        let reader = try reader { db in
            LocalReaderFixture.putMessage(db, chat: Self.channel, id: 5_242_880, sender: 1001, data: Self.price)
            LocalReaderFixture.exec(db, "DROP TABLE common")
        }
        XCTAssertThrowsError(try reader.getChatHistory(chatId: Self.channel)) {
            guard case LocalReaderError.databaseUnreadable = $0 else { return XCTFail("\($0)") }
        }
    }

    // MARK: Markdown

    // spectra-scenario: telegram-history-export / Message of type other from the local cache / a cached contact, a cached dice and a hidden topic
    func testACachedContactACachedDiceAndAHiddenTopicInADump() async throws {
        let dice = Self.word(0) + Self.bytes { $0.string("🎲"); $0.int32(5) }
        for (type, content, body) in [(Int32(8), [], "[contact]"), (41, dice, "[dice]"), (50, Self.word(0), "[other]")] {
            let reader = try reader { db in
                LocalReaderFixture.putCommon(db, "us1001", LocalReaderRecords.user("Ada", "Lovelace"))
                LocalReaderFixture.putMessage(db, chat: 777, id: 5_242_880, sender: 1001, data: Self.record(type, content))
            }
            let output = try LocalReaderFixture.copy(for: self).appendingPathComponent("chat.md")
            _ = try await reader.dumpChatToMarkdown(chatId: 777, outputPath: output.path)
            let markdown = try String(contentsOf: output, encoding: .utf8)
            XCTAssertTrue(markdown.contains(" Ada Lovelace**：\n\(body)\n"), markdown)
        }
    }

    /// An archive from before the reader named a dice keeps its `[other]` block, provisional or
    /// not, when the cache is archived again; a new archive gets the label.
    func testArchivingFromTheCacheAgainKeepsAnOtherBlock() async throws {
        let dice = Self.record(41, Self.word(0) + Self.bytes { $0.string("🎲"); $0.int32(5) }, id: 30)
        let cache = try reader { LocalReaderFixture.putMessage($0, chat: 777, id: 30, sender: 1001, data: dice) }
        let head = ArchiveDayFile.frontmatter(chatId: 777, day: "2025-10-09", utcOffset: "+08:00")
        let marker = ArchiveDayFile.provisionalMarker + "\n"
        func archive(over existing: String?) async throws -> (String, Int) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stored-type-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
            let file = dir.appendingPathComponent("777/2025-10-09.md")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let existing { try Data(existing.utf8).write(to: file) }
            let result = try await ChatArchiver.localCache(LocalCacheHistorySource(reader: cache))
                .archive(.init(chatId: 777, outputDir: dir, utcOffset: "+08:00"))
            return (try String(contentsOf: file, encoding: .utf8), result.newMessages + result.upgradedMessages)
        }
        for provisional in [marker, ""] {
            let existing = head + "<!-- msg:30 -->\n\(provisional)**16:53 User 1001**：\n[other]\n\n"
            let (text, changed) = try await archive(over: existing)
            XCTAssertEqual(text, existing)
            XCTAssertEqual(changed, 0)
        }
        let (text, changed) = try await archive(over: nil)
        XCTAssertEqual(text, head + "<!-- msg:30 -->\n\(marker)**16:53 User 1001**：\n[dice]\n\n")
        XCTAssertEqual(changed, 1)
    }
}
