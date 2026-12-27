import Foundation

/// Why the chat cache could not be used for one read or one change (capability telegram-chat-cache;
/// PsychQuant/che-msg#100). A closed list; the raw values are what the tools report.
public enum CacheUnavailable: String, CaseIterable, Error {
    /// The account that answers the call is not known, so neither is its directory.
    case accountUnknown = "account_unknown"
    /// A symbolic link, something another user owns, a file with a second name, or an access list that
    /// cannot be removed lies in the cache path.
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

/// What was read from the cache, or what a change did: with `unavailable`, `value` is what an empty cache
/// holds, and nothing was changed.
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
    /// Whether the caller asked for it (`remember_as`); otherwise a search recorded it in passing.
    public let remembered: Bool

    public init(chatId: Int64, title: String?, text: String, recordedAt: String, remembered: Bool = false) {
        self.chatId = chatId
        self.title = title
        self.text = text
        self.recordedAt = recordedAt
        self.remembered = remembered
    }
}

/// A chat's last-read mark before and after a change; nil: it has none.
public struct MarkMove: Equatable, Sendable {
    public let before: Int64?
    public let now: Int64?

    public init(before: Int64?, now: Int64?) {
        self.before = before
        self.now = now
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

    /// Records each of `texts`, in passing, and `rememberAs`, which the caller asked for, as aliases of the
    /// chat, in one change. An alias of another chat is replaced only by `rememberAs`, and is then the value.
    /// An alias that already names this chat with this title stays as it is, its time included, and a blank
    /// text is left out.
    public func recordAliases(_ texts: [String], rememberAs: String? = nil, chatId: Int64, title: String?) -> CacheRead<AliasRecord?> {
        let named = (texts.map { ($0, false) } + [rememberAs].compactMap { $0 }.map { ($0, true) })
            .map { (key: AliasKey.of($0.0), text: $0.0, asked: $0.1) }.filter { !$0.key.isEmpty }
        if named.isEmpty { return CacheRead(nil) }
        return change(AliasFile.self) { file, time in
            var replaced: AliasRecord?
            for (key, text, asked) in named {
                let known = file.aliases[key], isOfThisChat = known?.chatId == chatId
                if let known, !isOfThisChat {
                    if !asked { continue }
                    replaced = known.record
                }
                // Only ever true: the field is absent from an alias recorded in passing.
                let remembered = asked || (isOfThisChat && known?.remembered == true) ? true : nil
                if isOfThisChat, known?.title == title, known?.remembered == remembered { continue }
                file.aliases[key] = .init(chatId: chatId, title: title, text: text, recordedAt: time, remembered: remembered)
            }
            return replaced
        }
    }

    /// The id up to which the server has returned this chat's messages in answers to `since_last_read`.
    public func lastReadMark(chatId: Int64) -> CacheRead<Int64?> {
        read(LastReadFile.self).map { $0.chats["\(chatId)"]?.messageId }
    }

    /// Moves the chat's mark up to `messageId` for an answer that holds every message newer than `covered`.
    /// The mark as it is now decides, not the one the call read before: one that is already there or
    /// further stays, and so does one below `covered`, since messages after it are not in the answer.
    public func advanceLastReadMark(chatId: Int64, to messageId: Int64, after covered: Int64) -> CacheRead<MarkMove?> {
        change(LastReadFile.self) { file, time in
            let known = file.chats["\(chatId)"]?.messageId
            if let known, known >= messageId || known < covered { return MarkMove(before: known, now: known) }
            file.chats["\(chatId)"] = .init(messageId: messageId, updatedAt: time)
            return MarkMove(before: known, now: messageId)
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
    private func change<File: CacheFile, Value>(_ type: File.Type,
                                                _ body: (_ file: inout File, _ time: String) -> Value?) -> CacheRead<Value?> {
        do {
            guard let folder = try directory.open(creating: true) else { return CacheRead(nil, .unwritable) }
            let lock = try folder.lock(timeout: lockTimeout)
            defer { lock.release() }
            let before = try contents(of: type, in: folder)
            if before.unavailable == .unsupportedVersion { return CacheRead(nil, .unsupportedVersion) }
            let moment = now()
            var file = before.value
            let value = body(&file, Self.format(moment, "yyyy-MM-dd'T'HH:mm:ss'Z'"))
            if file == before.value, before.unavailable == nil { return CacheRead(value) }
            if before.unavailable == .corrupt {
                try folder.setAside(File.name, as: "\(File.name).corrupt-\(Self.format(moment, "yyyyMMdd-HHmmss"))")
            }
            try folder.write(file.data(), to: File.name)
            return CacheRead(value)
        } catch {
            return CacheRead(nil, error)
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

    /// The version decides first: the content of a newer file can have any shape. It is compared as a whole
    /// number of any size, since a `Double` or an `Int` cannot hold every one.
    static func parse(_ data: Data) -> CacheRead<Self> {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let number = object["version"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID()
        else { return CacheRead(Self(), .corrupt) }
        var version = number.decimalValue, whole = Decimal()
        NSDecimalRound(&whole, &version, 0, .down)
        guard whole == version, version >= 1 else { return CacheRead(Self(), .corrupt) }
        if version > Decimal(Self.version) { return CacheRead(Self(), .unsupportedVersion) }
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
        var remembered: Bool?

        enum CodingKeys: String, CodingKey {
            case chatId = "chat_id", title, text, recordedAt = "recorded_at", remembered
        }

        var record: AliasRecord {
            AliasRecord(chatId: chatId, title: title, text: text, recordedAt: recordedAt, remembered: remembered == true)
        }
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
