import Foundation

/// Where the archiver reads messages from: TDLib, or the local cache while another
/// process holds TDLib (telegram-chat-archive).
public protocol ArchiveHistorySource {
    /// One page of messages, newest first, starting below `fromMessageId` (0 = newest),
    /// as JSON message objects (`id`, `date`, `sender`, `is_outgoing`, `type`, `text`/`caption`).
    func page(chatId: Int64, fromMessageId: Int64, limit: Int) async throws -> [[String: Any]]
}

/// Writes a chat's messages into per-day Markdown files (PsychQuant/che-msg#69).
public struct ChatArchiver {
    public enum Source: String, Sendable { case tdlib, localCache = "local-cache" }

    public enum ArchiveError: Error, LocalizedError, Equatable {
        /// Another archive of this chat into the same directory is running.
        case inProgress(chatId: Int64)

        public var errorDescription: String? {
            switch self {
            case .inProgress(let chatId):
                return "another archive of chat \(chatId) into this output_dir is running; try again when it has finished"
            }
        }
    }

    public struct Request: Equatable, Sendable {
        public var chatId: Int64
        public var outputDir: URL
        public var afterMessageId: Int64?
        /// Start of `since_date` at the effective offset; ignored when `afterMessageId` is set.
        public var since: Date?
        public var utcOffset: String
        /// True when the caller gave no offset: `utcOffset` is then the server's, used only for a
        /// first archive, and the one the chat's day files record replaces it (#150).
        public var prefersRecordedOffset: Bool
        public var selfLabel: String
        public var maxMediaBytes: Int64?
        public var retryMediaMessageIds: [Int64]?

        public init(chatId: Int64, outputDir: URL, afterMessageId: Int64? = nil, since: Date? = nil,
                    utcOffset: String, selfLabel: String = "我", maxMediaBytes: Int64? = nil,
                    retryMediaMessageIds: [Int64]? = nil, prefersRecordedOffset: Bool = false) {
            self.chatId = chatId
            self.outputDir = outputDir
            self.afterMessageId = afterMessageId
            self.since = since
            self.utcOffset = utcOffset
            self.prefersRecordedOffset = prefersRecordedOffset
            self.selfLabel = selfLabel
            self.maxMediaBytes = maxMediaBytes
            self.retryMediaMessageIds = retryMediaMessageIds
        }

        /// The same request at the offset `recorded`: `since`, midnight of `since_date` at `utcOffset`,
        /// becomes midnight of that day at `recorded`, so a day means the same as in the day files.
        func continued(at recorded: String) -> Request {
            let seconds = { ArchiveDayFile.offsetSeconds($0) ?? 0 }
            var request = self
            request.since = since?.addingTimeInterval(TimeInterval(seconds(utcOffset) - seconds(recorded)))
            request.utcOffset = recorded
            return request
        }
    }

    public struct SkippedMedia: Equatable {
        public var messageId: Int64
        public var size: Int64
        public init(messageId: Int64, size: Int64) { self.messageId = messageId; self.size = size }
    }

    public struct Result: Equatable {
        public var mediaDownloaded = 0
        public var mediaSkipped: [SkippedMedia] = []
        public var mediaFailedIds: [Int64] = []
        public var mediaPendingLocalCache = 0
        /// Messages in range not written because the source gave them no date (local cache only; #75).
        public var undatedMessagesSkipped = 0
        /// Messages in range left out because they had not reached Telegram, still being sent or failed (#189).
        public var unsentMessagesSkipped = 0
        public var mediaRetriedIds: [Int64]?
        /// Retried ids whose message TDLib says no longer exists (#75); set with `mediaRetriedIds`.
        public var mediaGoneIds: [Int64]?
        public var files: [String] = []
        public var newMessages = 0
        public var mediaMessages = 0
        /// Blocks written earlier from the local cache that this call replaced (#72); not in `newMessages`.
        public var upgradedMessages = 0
        public var newestMessageId: Int64?
        /// The day file holding `newestMessageId` (relative to the output directory), written by this call or not.
        public var newestMessageFile: String?
        public var source: Source = .tdlib
        public var complete = false
        public var bookmarkSafe = false
        public var stoppedReason: String?
        public var retryAfterSeconds: Int?
        public var bookmarkUnsafeReason: String?
        /// When the archive is inside a git work tree: which, and that git should ignore it (#151).
        public var warning: String?

        /// The manifest returned to the caller: counts, ids and flags, never content.
        public func manifestJSON() -> String {
            var object: [String: Any] = [
                "files": files,
                "new_messages": newMessages,
                "media_messages": mediaMessages,
                "upgraded_messages": upgradedMessages,
                "newest_message_id": newestMessageId.map { NSNumber(value: $0) } ?? NSNull(),
                "newest_message_file": newestMessageFile ?? NSNull(),
                "source": source.rawValue,
                "complete": complete,
                "bookmark_safe": bookmarkSafe,
            ]
            object["media_downloaded"] = mediaDownloaded
            object["media_skipped"] = mediaSkipped.map { ["message_id": NSNumber(value: $0.messageId),
                                                          "size": NSNumber(value: $0.size)] }
            object["media_failed_ids"] = mediaFailedIds.map { NSNumber(value: $0) }
            object["media_pending_local_cache"] = mediaPendingLocalCache
            object["undated_messages_skipped"] = undatedMessagesSkipped
            if unsentMessagesSkipped > 0 { object["unsent_messages_skipped"] = unsentMessagesSkipped }
            if let mediaRetriedIds { object["media_retried_ids"] = mediaRetriedIds.map { NSNumber(value: $0) } }
            if let mediaGoneIds { object["media_gone_ids"] = mediaGoneIds.map { NSNumber(value: $0) } }
            if let stoppedReason { object["stopped_reason"] = stoppedReason }
            if let retryAfterSeconds { object["retry_after_seconds"] = retryAfterSeconds }
            if let bookmarkUnsafeReason { object["bookmark_unsafe_reason"] = bookmarkUnsafeReason }
            if let warning { object["warning"] = warning }
            let data = (try? JSONOutput.data(object)) ?? Data("{}".utf8)
            return String(decoding: data, as: UTF8.self)
        }
    }

    public let source: ArchiveHistorySource
    public let sourceKind: Source
    /// Display names for user ids (TDLib path); nil leaves senders as `User <id>`.
    public let resolveNames: (([[String: Any]]) async -> [Int64: String])?
    /// True when TDLib reports `connectionStateReady`; asked once, at the end.
    public let isSynced: () -> Bool
    public let pageSize: Int
    /// Waits the given number of seconds (injected so tests do not sleep).
    public let sleep: (Int) async -> Void
    /// Downloads media on the TDLib path; nil on the local-cache path.
    public let media: ArchiveMediaDownloading?

    public init(source: ArchiveHistorySource, sourceKind: Source,
                resolveNames: (([[String: Any]]) async -> [Int64: String])? = nil,
                isSynced: @escaping () -> Bool, pageSize: Int = 100,
                sleep: @escaping (Int) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0) * 1_000_000_000) },
                media: ArchiveMediaDownloading? = nil) {
        self.source = source
        self.sourceKind = sourceKind
        self.resolveNames = resolveNames
        self.isSynced = isSynced
        self.pageSize = pageSize
        self.sleep = sleep
        self.media = media
    }

    public func archive(_ given: Request) async throws -> Result {
        var request = given
        var result = Result()
        result.source = sourceKind
        let chatDir = request.outputDir.appendingPathComponent(String(request.chatId))
        try FileManager.default.createDirectory(at: chatDir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // Day files are read, merged and replaced; two archives of one chat into one directory
        // at once would drop each other's blocks, so one holds a lock for the whole call.
        let lock = open(chatDir.appendingPathComponent(".archive.lock").path,
                        O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw ArchiveError.inProgress(chatId: request.chatId) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        // Runs before the close above, which alone would leave the lock with any child process
        // that still has a copy of the descriptor (#159).
        defer { flock(lock, LOCK_UN) }
        // Before any page is read: a day file at another offset (or without one) would leave
        // the directory with mixed offsets if the refusal came while writing.
        if request.prefersRecordedOffset {
            // Under the lock, so day files another run has just written count (#150).
            if let recorded = try ArchiveDayFile.recordedOffset(directory: chatDir) { request = request.continued(at: recorded) }
        } else {
            try ArchiveDayFile.checkOffsets(directory: chatDir, utcOffset: request.utcOffset)
        }
        let offset = ArchiveDayFile.offsetSeconds(request.utcOffset) ?? 0
        var files: Set<String> = []
        var seen: Set<Int64> = []
        var fromMessageId: Int64 = 0

        // Paging stops at an empty page (the beginning of the history), at the first message
        // at or below the bound, or when a page brings nothing new (a source that repeats).
        var reachedBound = false
        var leftOutPending = false
        while true {
            guard let page = try await fetchPage(request.chatId, fromMessageId, into: &result) else { break }
            if page.isEmpty { reachedBound = true; break }
            var inBound: [[String: Any]] = []
            var fresh = 0
            for message in page {
                guard let id = Self.id(of: message), seen.insert(id).inserted else { continue }
                fresh += 1
                if isBelowBound(message, id: id, request) {
                    reachedBound = true
                    // Telegram can still give it a date after `since`.
                    if request.afterMessageId == nil, message["sending_state"] as? String == SendState.pendingLabel { leftOutPending = true }
                } else if let state = message["sending_state"] as? String {
                    result.unsentMessagesSkipped += 1
                    if state == SendState.pendingLabel { leftOutPending = true }
                } else {
                    inBound.append(message)
                }
            }
            if !inBound.isEmpty {
                try await write(inBound, request, chatDir: chatDir, offset: offset, into: &result, files: &files)
            }
            guard !reachedBound, fresh > 0, let lowest = page.compactMap(Self.id(of:)).min() else { break }
            fromMessageId = lowest
        }
        try await retryMedia(request, chatDir: chatDir, into: &result)
        // An id can fail in the walk and again (or not) on retry; list each once, and not
        // at all when the retry saved it or found the message gone.
        let settled = Set((result.mediaRetriedIds ?? []) + (result.mediaGoneIds ?? []))
        var listed = Set<Int64>()
        result.mediaFailedIds = result.mediaFailedIds.filter { !settled.contains($0) && listed.insert($0).inserted }
        result.files = files.sorted()
        result.complete = reachedBound && result.stoppedReason == nil
        if !reachedBound && result.stoppedReason == nil { result.stoppedReason = "no-progress" }
        if !reachedBound {
            result.bookmarkUnsafeReason = "incomplete"
        } else if sourceKind == .localCache {
            result.bookmarkUnsafeReason = "local-cache"
        } else if !isSynced() {
            result.bookmarkUnsafeReason = "not-synced"
        } else if leftOutPending {
            // Its id changes when it is sent, and can then be below newestMessageId: a bookmark there
            // would hide it from every later run. A failed one is no reason: sent again, it gets a newer id (#189).
            result.bookmarkUnsafeReason = "pending-message"
        }
        result.bookmarkSafe = result.bookmarkUnsafeReason == nil
        result.warning = ArchiveLocation.gitWorkTreeWarning(chatDir)
        return result
    }

    /// The longest rate-limit wait the archiver sleeps through before retrying once.
    public static let maxFloodWaitSeconds = 60

    /// One page, sleeping through a short rate-limit wait once. Returns nil (with the stop
    /// recorded in `result`) when the wait is long or repeats; other errors are thrown.
    private func fetchPage(_ chatId: Int64, _ fromMessageId: Int64,
                           into result: inout Result) async throws -> [[String: Any]]? {
        var retried = false
        while true {
            try Task.checkCancellation()
            do {
                return try await source.page(chatId: chatId, fromMessageId: fromMessageId, limit: pageSize)
            } catch {
                guard let seconds = Self.floodWaitSeconds(error) else { throw error }
                if !retried && seconds <= Self.maxFloodWaitSeconds {
                    retried = true
                    await sleep(seconds)
                    continue
                }
                result.stoppedReason = "flood_wait"
                result.retryAfterSeconds = seconds
                return nil
            }
        }
    }

    /// The wait in seconds from a rate-limit error, or nil for any other error. TDLib waits out
    /// a server `FLOOD_WAIT_<n>` itself and, once that exceeds its limit, reports
    /// `429 "Too Many Requests: retry after <n>"` (td/telegram/net/NetQueryDelayer.cpp); the
    /// `FLOOD_WAIT_<n>` form is kept for errors passed through unchanged.
    static func floodWaitSeconds(_ error: Error) -> Int? {
        guard case TDLibClient.TDError.tdlibError(_, let message) = error else { return nil }
        for marker in ["retry after ", "FLOOD_WAIT_"] {
            guard let range = message.range(of: marker) else { continue }
            let digits = message[range.upperBound...].prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty else { continue }
            // TDLib clamps waits to 14 days; a number too large to parse is a long wait too.
            return min(Int(digits) ?? maxReportedWaitSeconds, maxReportedWaitSeconds)
        }
        return nil
    }

    /// The longest wait reported (TDLib's own clamp in NetQueryDelayer).
    static let maxReportedWaitSeconds = 14 * 24 * 60 * 60

    /// True when fetching a message failed because TDLib says it does not exist: code 404, which
    /// td_api.tl documents for `getMessage` ("Returns a 404 error if the message doesn't exist"),
    /// or code 400 with exactly `Message not found`. Anything else (`Chat not found`, a rate
    /// limit, no session) can be temporary, so the id stays pending (#75).
    static func messageIsGone(_ error: Error) -> Bool {
        guard case TDLibClient.TDError.tdlibError(let code, let message) = error else { return false }
        return code == 404 || (code == 400 && message == "Message not found")
    }

    private func isBelowBound(_ message: [String: Any], id: Int64, _ request: Request) -> Bool {
        if let after = request.afterMessageId { return id <= after }
        if let since = request.since, let date = messageDate(message) { return date < since }
        return false
    }

    private func write(_ messages: [[String: Any]], _ request: Request, chatDir: URL, offset: Int,
                       into result: inout Result, files: inout Set<String>) async throws {
        let names = await resolveNames?(messages) ?? [:]
        var byDay: [String: [ArchiveMessage]] = [:]
        var media: [Int64: Bool] = [:]
        for message in messages {
            guard let id = Self.id(of: message) else { continue }
            // Without a date there is no day to file it under. Only the local cache gives such a
            // message, and that run never advances the bookmark, so a later TDLib run adds it.
            guard let date = messageDate(message) else { result.undatedMessagesSkipped += 1; continue }
            let type = (message["type"] as? String) ?? "other"
            let archived = ArchiveMessage(id: id, date: date, sender: senderLabel(message, names, request.selfLabel),
                                          body: ArchiveDayFile.body(of: message, messageId: id))
            let day = ArchiveDayFile.dayKey(for: date, offsetSeconds: offset)
            byDay[day, default: []].append(archived)
            media[id] = ArchiveDayFile.fileTypes.contains(type)
            if id > (result.newestMessageId ?? .min) {
                result.newestMessageId = id
                result.newestMessageFile = "\(request.chatId)/\(day).md"
            }
        }
        // Text first: an interrupted run then keeps the page's messages even if a large
        // download had not finished. Blocks from the local cache are written provisional, and a
        // TDLib run replaces them (#72).
        for (day, dayMessages) in byDay {
            // A caller that has given up on the archive relies on it writing no further file (#62).
            try Task.checkCancellation()
            let (added, upgraded) = try ArchiveDayFile.write(directory: chatDir, chatId: request.chatId, day: day,
                                                             utcOffset: request.utcOffset, messages: dayMessages,
                                                             provisional: sourceKind == .localCache)
            guard !added.isEmpty || !upgraded.isEmpty else { continue }
            result.newMessages += added.count
            result.mediaMessages += added.filter { media[$0] == true }.count
            result.upgradedMessages += upgraded.count
            files.insert("\(request.chatId)/\(day).md")
        }
        try await ensureMedia(messages, chatDir: chatDir, maxBytes: request.maxMediaBytes, into: &result)
    }

    /// Downloads (TDLib path) or counts as pending (local cache) the media of `messages`.
    private func ensureMedia(_ messages: [[String: Any]], chatDir: URL, maxBytes: Int64?,
                             into result: inout Result) async throws {
        for message in messages {
            try Task.checkCancellation()
            guard let media else {
                // The local reader gives a message's type but no file info, so count by type.
                if let type = message["type"] as? String, ArchiveDayFile.fileTypes.contains(type),
                   let id = Self.id(of: message),
                   !ArchiveMedia.holdsFile(ArchiveMedia.directory(chatDir: chatDir, messageId: id)) {
                    result.mediaPendingLocalCache += 1
                }
                continue
            }
            guard ArchiveMedia.file(of: message) != nil else { continue }
            switch await ArchiveMedia.ensure(message, chatDir: chatDir, downloader: media, maxBytes: maxBytes) {
            case .downloaded: result.mediaDownloaded += 1
            case .skipped(let size): result.mediaSkipped.append(.init(messageId: Self.id(of: message) ?? 0, size: size))
            case .failed: if let id = Self.id(of: message) { result.mediaFailedIds.append(id) }
            case .alreadyPresent, .noFile: break
            }
        }
    }

    /// Retries the media of `retryMediaMessageIds` by fetching each message by id; an id whose
    /// message no longer exists is listed in `mediaGoneIds` instead of failing again.
    private func retryMedia(_ request: Request, chatDir: URL, into result: inout Result) async throws {
        guard let requested = request.retryMediaMessageIds, !requested.isEmpty else { return }
        var unique = Set<Int64>()
        let ids = requested.filter { unique.insert($0).inserted }
        guard let media else { result.mediaFailedIds.append(contentsOf: ids); return }
        var retried: [Int64] = []
        var gone: [Int64] = []
        for id in ids {
            try Task.checkCancellation()
            let message: [String: Any]
            do {
                message = try await media.message(chatId: request.chatId, messageId: id)
            } catch {
                // A deleted message would otherwise be retried on every run.
                if Self.messageIsGone(error) { gone.append(id) } else { result.mediaFailedIds.append(id) }
                continue
            }
            // Never sent (#189): this id is gone once it is sent, and a failed one is not in the archive.
            if message["sending_state"] != nil { gone.append(id); continue }
            switch await ArchiveMedia.ensure(message, chatDir: chatDir, downloader: media, maxBytes: request.maxMediaBytes) {
            case .downloaded:
                result.mediaDownloaded += 1
                retried.append(id)
            case .alreadyPresent:
                retried.append(id)
            case .skipped(let size):
                result.mediaSkipped.append(.init(messageId: id, size: size))
            case .failed, .noFile:
                result.mediaFailedIds.append(id)
            }
        }
        result.mediaRetriedIds = retried
        result.mediaGoneIds = gone
    }

    private func senderLabel(_ message: [String: Any], _ names: [Int64: String], _ selfLabel: String) -> String {
        if (message["is_outgoing"] as? Bool) == true { return selfLabel }
        guard let sender = message["sender"] as? [String: Any] else { return "Unknown" }
        if let uid = userIdFromSender(sender) { return names[uid] ?? "User \(uid)" }
        if let chat = sender["chat_id"] as? NSNumber { return "Chat \(chat.int64Value)" }
        return "Unknown"
    }

    static func id(of message: [String: Any]) -> Int64? {
        (message["id"] as? NSNumber)?.int64Value
    }
}
