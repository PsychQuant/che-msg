/// The active usernames in a user or channel record (PsychQuant/che-msg#100). They lie far behind
/// the name, so every field before them is read, as `UserManager::User::parse` and
/// `ChatManager::Channel::parse` of TDLib 1.8.60 do, with their version conditions. A record that
/// cannot be read that far throws; no username is guessed.
extension TDLibRecordDecoder {
    private static let fixMinUsers: Int32 = 10

    /// Flags: `is_received` 0, `is_bot` 3, `is_inline_bot` 6, `legacy_has_username` 9, `has_photo` 10,
    /// `legacy_is_restricted` 11, `has_language_code` 12, `have_access_hash` 13, `has_cache_version` 17,
    /// `has_is_contact` 18, `has_restriction_reasons` 21, `has_emoji_status` 27, `has_usernames` 28.
    static func userUsernames(_ record: [UInt8]) throws -> [String] {
        var reader = TLReader(record)
        let user = try readUser(&reader)
        let flags = user.flags, version = user.version
        guard let place = try usernamesPlace(flags, legacyBit: 9) else { return [] }
        if place == .legacy { return try legacyUsername(&reader) }
        _ = try reader.string()  // phone_number
        if isSet(flags, version < fixMinUsers ? 0 : 13) { _ = try reader.int64() }
        if isSet(flags, 10) { try TDLibPhotoSkipper.skipProfilePhoto(&reader, version: version) }
        if !isSet(flags, 18) { _ = try reader.int64() }  // the two link states, one word each
        _ = try reader.int32()  // was_online
        try skipRestriction(&reader, legacy: isSet(flags, 11), reasons: isSet(flags, 21))
        if isSet(flags, 6) { _ = try reader.string() }   // inline_query_placeholder
        if isSet(flags, 3) { _ = try reader.int32() }    // bot_info_version
        if isSet(flags, 12) { _ = try reader.string() }  // language_code
        if isSet(flags, 17) { _ = try reader.int32() }   // cache_version
        if isSet(flags, 27) { try skipEmojiStatus(&reader) }
        return try activeUsernames(&reader)
    }

    /// Flags: `is_megagroup` 7, `has_photo` 9, `legacy_has_username` 10, `legacy_is_restricted` 11,
    /// `has_participant_count` 13, `have_default_permissions` 14, `has_cache_version` 16,
    /// `has_restriction_reasons` 20, `has_usernames` 28.
    static func channelUsernames(_ record: [UInt8]) throws -> [String] {
        var reader = TLReader(record)
        let channel = try readChannel(&reader)
        let flags = channel.flags, version = channel.version
        guard let place = try usernamesPlace(flags, legacyBit: 10) else { return [] }
        if isSet(flags, 9) { try TDLibPhotoSkipper.skipDialogPhoto(&reader, version: version) }
        if place == .legacy { return try legacyUsername(&reader) }
        _ = try reader.int32()  // date
        try skipRestriction(&reader, legacy: isSet(flags, 11), reasons: isSet(flags, 20))
        if isSet(flags, 13) { _ = try reader.int32() }  // participant_count
        if isSet(flags, 7), isSet(flags, 14) {          // default_permissions
            if version >= makeParticipantFlags64Bit { _ = try reader.int64() } else { _ = try reader.uint32() }
        }
        if isSet(flags, 16) { _ = try reader.int32() }  // cache_version
        return try activeUsernames(&reader)
    }

    private enum UsernamesPlace { case legacy, list }

    /// Where the flags say the usernames are; nil when there are none.
    private static func usernamesPlace(_ flags: UInt32, legacyBit: UInt32) throws -> UsernamesPlace? {
        switch (isSet(flags, legacyBit), isSet(flags, 28)) {
        case (false, false): return nil
        case (true, false): return .legacy
        case (false, true): return .list
        case (true, true): throw Undecodable()
        }
    }

    private static func legacyUsername(_ reader: inout TLReader) throws -> [String] {
        let bytes = try reader.string()
        return bytes.isEmpty ? [] : [try username(bytes)]
    }

    /// `Usernames::parse` up to the active ones. Flags: `has_many_active_usernames` 0,
    /// `has_disabled_usernames` 1, `has_editable_username` 2, `has_active_usernames` 3,
    /// `is_editable_username_disabled` 4, `has_other_editable_usernames` 5.
    private static func activeUsernames(_ reader: inout TLReader) throws -> [String] {
        let flags = try reader.flags(count: 6)
        guard isSet(flags, 3) || isSet(flags, 0) else { return [] }
        guard isSet(flags, 4) || isSet(flags, 0) else { return [try username(reader.string())] }
        return try list(&reader) { try username($0.string()) }
    }

    /// Letters, digits and underscores (`is_valid_username`, td/telegram/misc.cpp). Anything else
    /// means that the bytes are not a username, so a record read out of step gives no false one.
    private static func username(_ bytes: [UInt8]) throws -> String {
        let letters = UInt8(ascii: "a")...UInt8(ascii: "z"), capitals = UInt8(ascii: "A")...UInt8(ascii: "Z")
        let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        guard (1...32).contains(bytes.count), bytes.allSatisfy({
            letters.contains($0) || capitals.contains($0) || digits.contains($0) || $0 == UInt8(ascii: "_")
        }) else { throw Undecodable() }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// A legacy restriction reason is one string; now each is platform, reason and description.
    private static func skipRestriction(_ reader: inout TLReader, legacy: Bool, reasons: Bool) throws {
        if legacy {
            _ = try reader.string()
        } else if reasons {
            _ = try list(&reader) { for _ in 0..<3 { _ = try $0.string() } }
        }
    }

    /// `EmojiStatus::parse`. Flags: custom emoji 0, until date 1, collectible 2, title 3, slug 4, gift 5.
    private static func skipEmojiStatus(_ reader: inout TLReader) throws {
        let flags = try reader.flags(count: 6)
        if isSet(flags, 0) { _ = try reader.int64() }
        if isSet(flags, 1) { _ = try reader.int32() }
        if isSet(flags, 2) { _ = try reader.int64() }
        if isSet(flags, 3) { _ = try reader.string() }
        if isSet(flags, 4) { _ = try reader.string() }
        if isSet(flags, 5) { for _ in 0..<4 { _ = try reader.int64() } }  // two emoji ids, four colors
    }

    /// A vector: its length, then its elements. A length beyond the bytes that are left is refused
    /// before anything is read, as TDLib does.
    private static func list<Element>(_ reader: inout TLReader,
                                      _ element: (inout TLReader) throws -> Element) throws -> [Element] {
        let count = Int(try reader.uint32())
        guard count <= reader.remaining else { throw Undecodable() }
        return try (0..<count).map { _ in try element(&reader) }
    }
}
