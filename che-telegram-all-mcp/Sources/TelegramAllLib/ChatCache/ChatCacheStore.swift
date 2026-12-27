import Foundation

/// Why the chat cache could not be used for one read or one change (capability telegram-chat-cache;
/// PsychQuant/che-msg#100). A closed list; the raw values are what the tools report.
public enum CacheUnavailable: String, CaseIterable, Error {
    /// The account that answers the call is not known, so neither is its directory.
    case accountUnknown = "account_unknown"
    /// A symbolic link, or something another user owns, lies in the cache path.
    case unsafePath = "unsafe_path"
    /// A directory or file cannot be created, read or replaced.
    case unwritable
    /// A cache file is not a JSON object of the expected shape.
    case corrupt
    /// A newer version wrote the file.
    case unsupportedVersion = "unsupported_version"
    /// Another process held the lock for too long.
    case busy
}

/// What was read from the cache: with `unavailable`, `value` is what an empty cache holds.
public struct CacheRead<Value: Equatable & Sendable>: Equatable, Sendable {
    public let value: Value
    public let unavailable: CacheUnavailable?

    public init(_ value: Value, _ unavailable: CacheUnavailable? = nil) {
        self.value = value
        self.unavailable = unavailable
    }
}

/// A name recorded for a chat.
public struct AliasRecord: Equatable, Sendable {
    public let chatId: Int64
    /// The chat's title when the alias was recorded; nil when the search gave none.
    public let title: String?
    /// The name as it was given.
    public let text: String
    /// UTC, `yyyy-MM-dd'T'HH:mm:ssZ`.
    public let recordedAt: String

    public init(chatId: Int64, title: String?, text: String, recordedAt: String) {
        self.chatId = chatId
        self.title = title
        self.text = text
        self.recordedAt = recordedAt
    }
}

/// The global local cache, one directory per Telegram account under `~/.che-msg/telegram/`, readable by its
/// owner only and outside every repository. It holds aliases and last-read marks, never message text.
///
/// The one owner of everything below its root: callers know neither paths nor formats. Nothing here throws,
/// so that a cache that cannot be used never makes a tool call fail.
public struct ChatCacheStore: Sendable {
    private let root: URL
    private let now: @Sendable () -> Date
    private let lockTimeout: TimeInterval
    private let owner: uid_t

    /// `~/.che-msg`, from the home directory and never from the working directory.
    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".che-msg")
    }

    public init(root: URL = defaultRoot, now: @escaping @Sendable () -> Date = { Date() }, lockTimeout: TimeInterval = 2) {
        self.init(root: root, now: now, lockTimeout: lockTimeout, owner: getuid())
    }

    /// `owner` is the user everything in the cache path must belong to; tests pass another to play a
    /// directory of someone else.
    init(root: URL, now: @escaping @Sendable () -> Date, lockTimeout: TimeInterval, owner: uid_t) {
        self.root = root
        self.now = now
        self.lockTimeout = lockTimeout
        self.owner = owner
    }

    /// The cache of the account with this Telegram user id. Touches no file.
    public func account(_ userId: Int64) -> AccountCache {
        AccountCache(directory: CacheDirectory(root: root, names: ["telegram", "\(userId)"], owner: owner),
                     now: now, lockTimeout: lockTimeout)
    }
}

/// One account's aliases and last-read marks.
public struct AccountCache: Sendable {
    let directory: CacheDirectory
    let now: @Sendable () -> Date
    let lockTimeout: TimeInterval

    /// The alias recorded under `key`, an `AliasKey`.
    public func alias(forKey key: String) -> CacheRead<AliasRecord?> {
        read(AliasFile.self).map { $0.aliases[key]?.record }
    }

    /// Records each of `texts` as an alias of the chat, in one change. An alias that already names this chat
    /// with this title stays as it is, its time included, and a blank text is left out. Nil when done.
    public func recordAliases(_ texts: [String], chatId: Int64, title: String?) -> CacheUnavailable? {
        let named = texts.map { (key: AliasKey.of($0), text: $0) }.filter { !$0.key.isEmpty }
        if named.isEmpty { return nil }
        return change(AliasFile.self) { file, time in
            for (key, text) in named {
                if let known = file.aliases[key], known.chatId == chatId, known.title == title { continue }
                file.aliases[key] = .init(chatId: chatId, title: title, text: text, recordedAt: time)
            }
        }
    }

    /// The id up to which this chat's messages have been returned to a caller that asked for new ones.
    public func lastReadMark(chatId: Int64) -> CacheRead<Int64?> {
        read(LastReadFile.self).map { $0.chats["\(chatId)"]?.messageId }
    }

    /// Moves the chat's mark up to `messageId`; a mark that is already there or further stays. Nil when done.
    public func advanceLastReadMark(chatId: Int64, to messageId: Int64) -> CacheUnavailable? {
        change(LastReadFile.self) { file, time in
            if let known = file.chats["\(chatId)"], known.messageId >= messageId { return }
            file.chats["\(chatId)"] = .init(messageId: messageId, updatedAt: time)
        }
    }

    // MARK: - Reading and changing a file

    /// Takes no lock: a file is only ever replaced as a whole.
    private func read<File: CacheFile>(_ type: File.Type) -> CacheRead<File> {
        do {
            guard let folder = try directory.open(creating: false) else { return CacheRead(File()) }
            return try contents(of: type, in: folder)
        } catch {
            return CacheRead(File(), error)
        }
    }

    private func contents<File: CacheFile>(of type: File.Type, in folder: CacheFolder) throws(CacheUnavailable) -> CacheRead<File> {
        switch try folder.read(File.name) {
        case .missing: return CacheRead(File())
        case .notAFile: return CacheRead(File(), .corrupt)
        case .data(let data): return File.parse(data)
        }
    }

    /// Reads, changes and replaces the file under the account's lock, so that changes made at the same time
    /// by several processes, or by several calls of this one, are all kept.
    private func change<File: CacheFile>(_ type: File.Type,
                                         _ body: (_ file: inout File, _ time: String) -> Void) -> CacheUnavailable? {
        do {
            guard let folder = try directory.open(creating: true) else { return .unwritable }
            let lock = try folder.lock(timeout: lockTimeout)
            defer { lock.release() }
            let before = try contents(of: type, in: folder)
            if before.unavailable == .unsupportedVersion { return .unsupportedVersion }
            let moment = now()
            var file = before.value
            body(&file, Self.format(moment, "yyyy-MM-dd'T'HH:mm:ss'Z'"))
            if file == before.value, before.unavailable == nil { return nil }
            if before.unavailable == .corrupt {
                try folder.setAside(File.name, as: "\(File.name).corrupt-\(Self.format(moment, "yyyyMMdd-HHmmss"))")
            }
            try folder.write(file.data(), to: File.name)
            return nil
        } catch {
            return error
        }
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

private extension CacheRead {
    func map<Other>(_ transform: (Value) -> Other) -> CacheRead<Other> { CacheRead<Other>(transform(value), unavailable) }
}

// MARK: - The files

/// A cache file: a JSON object whose `version` is 1.
private protocol CacheFile: Codable, Equatable, Sendable {
    static var name: String { get }
    init()
}

private extension CacheFile {
    static var version: Int { 1 }

    /// The version decides first: the content of a newer file can have any shape.
    static func parse(_ data: Data) -> CacheRead<Self> {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let number = object["version"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let version = Int(exactly: number.doubleValue), version >= 1 else { return CacheRead(Self(), .corrupt) }
        if version > Self.version { return CacheRead(Self(), .unsupportedVersion) }
        guard let file = try? JSONDecoder().decode(Self.self, from: data) else { return CacheRead(Self(), .corrupt) }
        return CacheRead(file)
    }

    func data() throws(CacheUnavailable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do { return try encoder.encode(self) } catch { throw .unwritable }
    }
}

private struct AliasFile: CacheFile {
    struct Entry: Codable, Equatable, Sendable {
        var chatId: Int64
        var title: String?
        var text: String
        var recordedAt: String

        enum CodingKeys: String, CodingKey {
            case chatId = "chat_id", title, text, recordedAt = "recorded_at"
        }

        var record: AliasRecord { AliasRecord(chatId: chatId, title: title, text: text, recordedAt: recordedAt) }
    }

    static let name = "aliases.json"
    var version = 1
    var aliases: [String: Entry] = [:]
}

private struct LastReadFile: CacheFile {
    struct Mark: Codable, Equatable, Sendable {
        var messageId: Int64
        var updatedAt: String

        enum CodingKeys: String, CodingKey {
            case messageId = "message_id", updatedAt = "updated_at"
        }
    }

    static let name = "last-read.json"
    var version = 1
    var chats: [String: Mark] = [:]
}
