import CTDLibSQLite
import XCTest
@testable import TelegramAllLib

/// `search_chats` by username, from TDLib's local cache (capability telegram-chat-search;
/// PsychQuant/che-msg#100). The records are built in the field order of `store()` in the TDLib
/// 1.8.60 sources, with fields after the usernames, so that they do not mirror the decoder.
final class LocalReaderUsernameTests: XCTestCase {
    private typealias Records = LocalReaderRecords

    private func ids(_ result: LocalTDLibReader.Result) throws -> [Int64] {
        let array = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.json.utf8)) as? [[String: Any]])
        return array.compactMap { ($0["id"] as? NSNumber)?.int64Value }
    }

    /// A reader over a cache with these chats, in this order, and records.
    private func reader(chats: [Int64], records: [String: [UInt8]]) throws -> LocalTDLibReader {
        let dir = try LocalReaderFixture.copy(for: self)
        let db = try LocalReaderFixture.openAsWriter(dir)
        defer { tdsqlite3_close(db) }
        for (position, id) in chats.enumerated() {
            LocalReaderFixture.putDialog(db, id: id, order: Int64(900 - position), folder: 0)
        }
        for (key, record) in records { LocalReaderFixture.putCommon(db, key, record) }
        return LocalTDLibReader(directory: dir.path)
    }

    // MARK: - Through search_chats

    // spectra-scenario: telegram-chat-search / Username found in the local cache / usernames after a profile photo, and of a supergroup
    func testUsernamesAreFound() throws {
        let reader = try reader(chats: [1001, -1_000_000_000_044], records: [
            "us1001": Records.user("Ada", "Lovelace", usernames: .many(["quietfox_example", "second_fox"]), photo: .remote),
            "ch44": Records.channel("Reading Club", megagroup: true, usernames: .one("pagefox_example"), photo: .remote),
        ])
        for (query, expected): (String, [Int64]) in [
            ("@quietfox", [1001]), ("second_fox", [1001]), ("pagefox", [-1_000_000_000_044]),
            ("fox_", [1001, -1_000_000_000_044]), ("@", []),
        ] {
            let result = try reader.searchChats(query: query)
            XCTAssertEqual(try ids(result), expected, query)
            XCTAssertEqual(result.undecodableCount, 0, query)
        }
    }

    // spectra-scenario: telegram-chat-search / Record without usernames needs no further decoding / user record with the usernames flag clear
    func testARecordWithoutUsernamesIsNotDecodedPastItsName() throws {
        var w = TLWriter()
        w.int32(57); w.uint32(flags(8)); w.uint32(0); w.string("Bob"); w.string("Chen")
        let reader = try reader(chats: [777], records: ["us777": w.bytes + [0xFF, 0xFF, 0xFF]])
        let result = try reader.searchChats(query: "chen")
        XCTAssertEqual(try ids(result), [777])
        XCTAssertEqual(result.undecodableCount, 0)
    }

    // spectra-scenario: telegram-chat-search / Username part not decodable / a profile photo in a form the reader does not decode
    func testAnUndecodableUsernamePartIsCountedOnceAndTheNameStillCompared() throws {
        var secret = TLWriter()
        secret.int32(57); secret.uint32(0); secret.int64(99); secret.int64(777)
        let reader = try reader(chats: [777, -2_000_000_000_001], records: [
            "us777": Records.user("Bob", "Chen", usernames: .one("quietfox_example"), photo: .localFile),
            "sc-1": secret.bytes,
        ])
        let byName = try reader.searchChats(query: "bob")
        XCTAssertEqual(try ids(byName), [777, -2_000_000_000_001])
        XCTAssertEqual(byName.undecodableCount, 1)
        let byUsername = try reader.searchChats(query: "quietfox")
        XCTAssertEqual(try ids(byUsername), [])
        XCTAssertEqual(byUsername.undecodableCount, 1, "why a chat may be missing from the answer")
    }

    func testASecretChatHasItsUsersUsernames() throws {
        var secret = TLWriter()
        secret.int32(57); secret.uint32(0); secret.int64(99); secret.int64(1001)
        let reader = try reader(chats: [-2_000_000_000_001], records: [
            "us1001": Records.user("Ada", usernames: .one("quietfox_example")), "sc-1": secret.bytes,
        ])
        XCTAssertEqual(try ids(reader.searchChats(query: "@quietfox")), [-2_000_000_000_001])
        XCTAssertEqual(try ids(reader.searchChats(query: "ada")), [-2_000_000_000_001])
    }

    // MARK: - The records

    /// Every optional field before the usernames, alone and together.
    func testUserFieldsBeforeTheUsernames() throws {
        let variants: [Set<Int>] = [[], [3], [6], [8], [12], [13], [17], [18], [21], [27], [3, 6, 12, 13, 17, 18, 21, 27]]
        for bits in variants {
            for photo in Records.StoredPhoto.decodable {
                let record = Records.user("Ada", bits.contains(8) ? "Lovelace" : nil, usernames: .one("quietfox"),
                                          photo: photo, bits: bits)
                XCTAssertEqual(try TDLibRecordDecoder.userUsernames(record), ["quietfox"], "\(bits) \(String(describing: photo))")
            }
        }
    }

    func testChannelFieldsBeforeTheUsernames() throws {
        let variants: [Set<Int>] = [[], [13], [16], [20], [13, 16, 20]]
        for megagroup in [false, true] {
            for bits in variants {
                for photo in Records.StoredPhoto.decodable {
                    let record = Records.channel("Club", megagroup: megagroup, usernames: .one("quietfox"), photo: photo, bits: bits)
                    XCTAssertEqual(try TDLibRecordDecoder.channelUsernames(record), ["quietfox"], "\(megagroup) \(bits)")
                }
            }
        }
    }

    /// `Usernames::store`: only the active ones count.
    func testTheFormsOfTheUsernames() throws {
        for (usernames, expected): (Records.StoredUsernames, [String]) in [
            (.one("a1_B"), ["a1_B"]), (.many(["one", "two", "three"]), ["one", "two", "three"]),
            (.onlyDisabled(["gone"]), []), (.editableDisabled(active: ["on"], disabled: ["off"]), ["on"]),
            (.editableDisabled(active: [], disabled: ["off"]), []), (.empty, []),
        ] {
            XCTAssertEqual(try TDLibRecordDecoder.userUsernames(Records.user("Ada", usernames: usernames)), expected)
            XCTAssertEqual(try TDLibRecordDecoder.channelUsernames(Records.channel("Club", megagroup: true, usernames: usernames)), expected)
        }
        XCTAssertEqual(try TDLibRecordDecoder.userUsernames(Records.user("Ada")), [])
        XCTAssertEqual(try TDLibRecordDecoder.channelUsernames(Records.channel("Club", megagroup: true)), [])
    }

    /// Records written before `has_usernames`: one username, right after the name or the photo.
    func testTheSingleUsernameOfOlderVersions() throws {
        var user = TLWriter()
        user.int32(47); user.uint32(flags(8, 9, 13)); user.string("Ada"); user.string("Lovelace"); user.string("quietfox")
        user.string("15550100"); user.int64(99)
        XCTAssertEqual(try TDLibRecordDecoder.userUsernames(user.bytes), ["quietfox"])
        var channel = TLWriter()
        channel.int32(45); channel.uint32(flags(7, 9, 10, 12)); channel.uint32(0); channel.int64(99); channel.string("Club")
        Records.StoredPhoto.remote.store(in: &channel)
        channel.string("quietfox"); channel.int32(1_700_000_000)
        XCTAssertEqual(try TDLibRecordDecoder.channelUsernames(channel.bytes), ["quietfox"])
    }

    /// What the reader does not know throws; nothing is guessed.
    func testWhatIsNotDecodedThrows() {
        for photo in [Records.StoredPhoto.localFile, .webLocation, .encrypted, .stickerSource, .unknownFlag] {
            XCTAssertThrowsError(try TDLibRecordDecoder.userUsernames(Records.user("Ada", usernames: .one("quietfox"), photo: photo)))
            XCTAssertThrowsError(try TDLibRecordDecoder.channelUsernames(
                Records.channel("Club", megagroup: true, usernames: .one("quietfox"), photo: photo)))
        }
        for name in ["", "quiet fox", "quiet\u{0}", "füchse", String(repeating: "a", count: 33)] {
            XCTAssertThrowsError(try TDLibRecordDecoder.userUsernames(Records.user("Ada", usernames: .one(name))), name)
        }
        XCTAssertThrowsError(try TDLibRecordDecoder.userUsernames(Records.user("Ada", usernames: .one("quietfox"), bits: [9])),
                             "both places at once")
    }

    /// A vector length beyond the record is refused before anything is reserved for it.
    func testAnImpossibleLengthThrows() {
        var w = TLWriter()
        w.int32(57); w.uint32(flags(18, 28)); w.uint32(0); w.string("Ada"); w.string("15550100"); w.int32(0)
        w.uint32(flags(0, 2, 3)); w.uint32(.max); w.string("quietfox")
        XCTAssertThrowsError(try TDLibRecordDecoder.userUsernames(w.bytes))
    }

    /// Cut anywhere before the end of the usernames, a record throws; it never crashes or gives
    /// other usernames.
    func testATruncatedRecordThrows() throws {
        let whole = Records.user("Ada", "Lovelace", usernames: .many(["quietfox", "second_fox"]), photo: .remote,
                                 bits: [3, 6, 12, 13, 17, 18, 21, 27])
        var decoded = 0
        for length in 0..<whole.count {
            guard let usernames = try? TDLibRecordDecoder.userUsernames(Array(whole[..<length])) else { continue }
            XCTAssertEqual(usernames, ["quietfox", "second_fox"], "cut to \(length)")
            decoded += 1
        }
        XCTAssertEqual(decoded, 21, "a byte of padding, the editable position, and the 16 bytes behind the usernames")
    }
}
