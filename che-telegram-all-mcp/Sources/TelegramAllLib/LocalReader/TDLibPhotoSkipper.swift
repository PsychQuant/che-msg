/// Reads past the profile photo in a user or channel record of TDLib 1.8.60 (`ProfilePhoto` and
/// `DialogPhoto` in td/telegram/DialogPhoto.hpp), which lies before the usernames. Follows the
/// `parse` functions, with their version conditions. Only what such a photo is stored as is read:
/// no file, or a photo on Telegram's servers; anything else throws `Undecodable`.
enum TDLibPhotoSkipper {
    private typealias Undecodable = TDLibRecordDecoder.Undecodable

    // `Version` values (td/telegram/Version.h) that changed the format.
    private static let storeFileId: Int32 = 1
    private static let storeFileOwnerId: Int32 = 6
    private static let storeFileEncryptionKey: Int32 = 7
    private static let addPhotoSizeSource: Int32 = 22
    private static let addDialogPhotoHasAnimation: Int32 = 27
    private static let removePhotoVolumeAndLocalId: Int32 = 32

    /// `parse(ProfilePhoto &)`: the photo, then its id.
    static func skipProfilePhoto(_ reader: inout TLReader, version: Int32) throws {
        try skipDialogPhoto(&reader, version: version)
        _ = try reader.int64()
    }

    /// `parse(DialogPhoto &)`: flags (files 0, animation 1, minithumbnail 2, personal 3), the small
    /// and the big file, the minithumbnail.
    static func skipDialogPhoto(_ reader: inout TLReader, version: Int32) throws {
        let flags = try version >= addDialogPhotoHasAnimation ? reader.flags(count: 4) : 1
        if flags & 1 != 0 {
            try skipFile(&reader, version: version)
            try skipFile(&reader, version: version)
        }
        if flags & 1 << 2 != 0 { _ = try reader.string() }
    }

    /// `FileManager::parse_file`: the store type (0 empty, 4 remote), flags (encryption key 0,
    /// expected size 1, secure key 2, 64-bit size 3), location, size, name, owner.
    private static func skipFile(_ reader: inout TLReader, version: Int32) throws {
        guard version >= storeFileId else { return }
        let storeType = try reader.int32()
        if storeType == 0 { return }
        guard storeType == 4 else { throw Undecodable() }
        let flags = try version >= storeFileEncryptionKey ? reader.flags(count: 4) : 0
        guard flags & 0b101 == 0 else { throw Undecodable() }
        try skipRemotePhotoLocation(&reader, version: version)
        if flags & 1 << 3 != 0 { _ = try reader.int64() } else { _ = try reader.int32() }
        _ = try reader.string()
        if version >= storeFileOwnerId { _ = try reader.int64() }
    }

    /// `FullRemoteFileLocation::parse` for a photo: the file type with the web (bit 24) and file
    /// reference (bit 25) flags, the data center, the file reference, `PhotoRemoteFileLocation`.
    private static func skipRemotePhotoLocation(_ reader: inout TLReader, version: Int32) throws {
        let type = try reader.uint32()
        let hasFileReference = type & 1 << 25 != 0
        // Thumbnail, ProfilePhoto, Photo; a web location keeps its bit and is refused here.
        guard (0...2).contains(type & ~(1 << 25)) else { throw Undecodable() }
        _ = try reader.int32()
        if hasFileReference { _ = try reader.string() }
        _ = try reader.int64()  // id
        _ = try reader.int64()  // access_hash
        if version >= removePhotoVolumeAndLocalId { return try skipSource(&reader, legacy: false) }
        _ = try reader.int64()  // volume_id
        if version >= addPhotoSizeSource { try skipSource(&reader, legacy: true) } else { _ = try reader.int64() }
        _ = try reader.int32()  // local_id
    }

    /// `PhotoSizeSource::parse`: the variant, then a body of fixed length. The variants of sticker
    /// sets are not a profile photo's.
    private static func skipSource(_ reader: inout TLReader, legacy: Bool) throws {
        let words: Int
        switch try reader.int32() {
        case 0 where legacy: words = 2  // Legacy: secret
        case 1: words = 2               // Thumbnail: file type, thumbnail type
        case 2, 3: words = 4            // DialogPhotoSmall, DialogPhotoBig: dialog id, access hash
        case 5: words = 5               // FullLegacy: volume id, secret, local id
        case 6, 7: words = 7            // the two DialogPhoto…Legacy: as 2 and 3, volume id, local id
        default: throw Undecodable()
        }
        for _ in 0..<words { _ = try reader.uint32() }
    }
}

extension TLReader {
    /// A flag word of a structure with `count` flags. Another bit set means that the bytes are not
    /// that structure; TDLib refuses them too (END_PARSE_FLAGS).
    mutating func flags(count: UInt32) throws -> UInt32 {
        let word = try uint32()
        guard word >> count == 0 else { throw TDLibRecordDecoder.Undecodable() }
        return word
    }
}
