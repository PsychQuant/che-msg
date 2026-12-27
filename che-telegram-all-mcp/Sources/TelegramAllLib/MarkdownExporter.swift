import Foundation

/// What `MarkdownExporter` reads: `TDLibClient` in production, a stand-in in
/// tests, so the export root check is testable without TDLib (#21).
public protocol MarkdownExportSource {
    func getChat(chatId: Int64) async throws -> String
    func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                        sinceDate: Foundation.Date?, untilDate: Foundation.Date?) async throws -> String
    func getUser(userId: Int64) async throws -> String
}

extension TDLibClient: MarkdownExportSource {}

/// Orchestrates exporting a Telegram chat's history to a Markdown file.
///
/// Workflow:
///   1. Validate output_path: inside the export root when one is set (#21),
///      and its parent directory exists and is writable.
///   2. Fetch messages via `TDLibClient.getChatHistory` (with pagination + date filter).
///   3. Batch-resolve sender user_ids → display names (with fallback).
///   4. Render Markdown (day-grouped headings + `HH:mm sender: text` lines).
///   5. Write file, return summary metadata JSON string.
public struct MarkdownExporter {

    /// Error cases distinct enough for callers to branch on.
    public enum ExportError: LocalizedError {
        case outputPathNotWritable(path: String)
        case invalidDateFormat(String)
        /// `path` is not inside `root` (`CHE_TELEGRAM_ALL_EXPORT_ROOT` as
        /// configured), or could not be resolved to tell (#21).
        case outsideExportRoot(path: String, root: String)
        /// `CHE_TELEGRAM_ALL_EXPORT_ROOT` is not an absolute path to an
        /// existing directory, so no dump is written (#21).
        case exportRootUnusable(root: String)
        /// `path` is inside a `.claude` directory (`ArchiveLocation`), as
        /// given or through a symbolic link (#151).
        case insideClaudeDirectory(path: String, how: ArchiveLocation.Inside)
        /// `path` names a file agents load as instructions
        /// (`AgentInstructionFile`), as given or through a symbolic link (#151).
        case agentInstructionFile(path: String, how: ArchiveLocation.Inside)
        /// The chat's history is not a JSON list of messages. Not an empty dump:
        /// that would say the chat has no messages (#102).
        case historyUnreadable

        public var errorDescription: String? {
            switch self {
            case .outputPathNotWritable(let path):
                return "Output path is not writable: \(path)"
            case .outsideExportRoot(let path, let root):
                return "Output path is outside \(ExportRoot.environmentVariable) (\(root)) or could not be resolved: \(path)"
            case .exportRootUnusable(let root):
                return "\(ExportRoot.environmentVariable) is not an absolute path to an existing directory: \(root)"
            case .insideClaudeDirectory(let path, let how):
                // The reason first and the path last: a long error is cut off at its end.
                let leads = how == .asGiven ? "is inside" : "leads into"
                return "Output path \(leads) a .claude directory, where Claude Code loads .md files as instructions; "
                    + "a dump is text other people wrote; nothing was written; choose a path outside .claude; got \"\(path)\""
            case .agentInstructionFile(let path, let how):
                let names = AgentInstructionFile.names
                let list = names.dropLast().joined(separator: ", ") + " or " + (names.last ?? "")
                return "Output path \(how == .asGiven ? "is" : "leads to") a file AI agents load as instructions "
                    + "(\(list)); a dump is text other people wrote; nothing was written; choose another file name; got \"\(path)\""
            case .historyUnreadable:
                return "The chat history could not be read as a list of messages; nothing was written."
            case .invalidDateFormat(let value):
                return "Invalid date format: \(value)"
            }
        }
    }

    private let client: MarkdownExportSource
    /// `CHE_TELEGRAM_ALL_EXPORT_ROOT` as the server read it; nil means no
    /// root (the CLI passes none).
    private let exportRoot: String?

    public init(client: MarkdownExportSource, exportRoot: String? = nil) {
        self.client = client
        self.exportRoot = exportRoot
    }

    /// Main entry point. Returns a JSON string with summary metadata.
    public func dumpChatToMarkdown(
        chatId: Int64,
        outputPath: String,
        maxMessages: Int = 5000,
        sinceDate: Foundation.Date? = nil,
        untilDate: Foundation.Date? = nil,
        selfLabel: String = "我"
    ) async throws -> String {
        try validateOutputPath(outputPath, exportRoot: exportRoot)

        // Fetch the chat for title, type (for secret chat warning), and context.
        let chatJSON = try await client.getChat(chatId: chatId)
        let chatDict = jsonObject(chatJSON) ?? [:]
        let chatTitle = (chatDict["title"] as? String) ?? "Chat \(chatId)"
        let isSecret = (chatDict["type"] as? String) == "secret"

        // Fetch messages with bulk pagination + date filter.
        let messagesJSON = try await client.getChatHistory(
            chatId: chatId,
            limit: 100,
            fromMessageId: 0,
            maxMessages: maxMessages,
            sinceDate: sinceDate,
            untilDate: untilDate
        )
        guard let history = jsonArray(messagesJSON) else { throw ExportError.historyUnreadable }
        // A message that has not reached Telegram is not part of the conversation (#189).
        let messages = history.filter { $0["sending_state"] == nil }

        // Batch-resolve sender names.
        let senderNames = await resolveSenderNames(in: messages) { userId in
            try await self.client.getUser(userId: userId)
        }

        // Format Markdown.
        let markdown = formatMarkdown(
            messages: messages,
            senderNames: senderNames,
            selfLabel: selfLabel,
            chatTitle: chatTitle,
            chatId: chatId,
            sinceDate: sinceDate,
            untilDate: untilDate,
            exportedAt: Foundation.Date()
        )

        // Write file.
        try markdown.write(toFile: outputPath, atomically: true, encoding: .utf8)

        // Build summary metadata.
        return buildSummaryJSON(
            path: outputPath,
            messages: messages,
            senderNames: senderNames,
            sinceDate: sinceDate,
            untilDate: untilDate,
            isSecretChat: isSecret,
            unsentSkipped: history.count - messages.count
        )
    }

    // MARK: - JSON plumbing (internal so tests can exercise)

    internal func jsonObject(_ s: String) -> [String: Any]? {
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }

    internal func jsonArray(_ s: String) -> [[String: Any]]? {
        guard let data = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return nil }
        return arr
    }
}

// MARK: - Pure helpers (file-scope `internal` for test access)

/// Check, before anything is fetched, that `path` may be written:
/// - when `exportRoot` is set (#21), the root resolves to an existing
///   directory (else `ExportError.exportRootUnusable`) and `path`, symlinks
///   resolved on its longest existing prefix, lies strictly inside it (else
///   `ExportError.outsideExportRoot`);
/// - it is not inside a `.claude` directory, with or without an `exportRoot`
///   (#151, else `ExportError.insideClaudeDirectory`);
/// - it does not name a file agents load as instructions, with or without an
///   `exportRoot` (#151, else `ExportError.agentInstructionFile`);
/// - its parent directory exists and is writable (else
///   `ExportError.outputPathNotWritable`).
/// Shared by both dump write paths, `MarkdownExporter` and `LocalTDLibReader`; the CLI also calls it before it
/// opens TDLib (#157).
public func validateOutputPath(_ path: String, exportRoot: String? = nil) throws {
    if let exportRoot {
        guard let root = resolvedExportRoot(exportRoot) else {
            throw MarkdownExporter.ExportError.exportRootUnusable(root: exportRoot)
        }
        guard let target = resolvedOnLongestExistingPrefix(path), isStrictlyInside(target, root: root) else {
            throw MarkdownExporter.ExportError.outsideExportRoot(path: path, root: exportRoot)
        }
    }
    if let how = ArchiveLocation.insideClaudeDirectory(path: path) {
        throw MarkdownExporter.ExportError.insideClaudeDirectory(path: path, how: how)
    }
    if let how = AgentInstructionFile.isNamed(by: path) {
        throw MarkdownExporter.ExportError.agentInstructionFile(path: path, how: how)
    }
    let url = URL(fileURLWithPath: path)
    let parent = url.deletingLastPathComponent()
    let fm = FileManager.default
    var isDir: ObjCBool = false
    let exists = fm.fileExists(atPath: parent.path, isDirectory: &isDir)
    if !exists || !isDir.boolValue || !fm.isWritableFile(atPath: parent.path) {
        throw MarkdownExporter.ExportError.outputPathNotWritable(path: path)
    }
}

/// Given messages with `sender.user_id` fields and a lookup closure returning a user JSON
/// (or throwing), build a `[userId: displayName]` cache. Throws by sender are caught and
/// replaced with fallback `User <id>` labels — the overall operation MUST NOT abort.
///
/// The lookup closure receives the user id and returns the JSON string produced by TDLib
/// `getUser` (same format as `TDLibClient.getUser`). Parseable fields `first_name` and
/// `last_name` are combined; if both are empty, falls back to `User <id>`.
internal func resolveSenderNames(
    in messages: [[String: Any]],
    lookup: (Int64) async throws -> String
) async -> [Int64: String] {
    var unique: Set<Int64> = []
    for msg in messages {
        if let sender = msg["sender"] as? [String: Any],
           let uid = userIdFromSender(sender) {
            unique.insert(uid)
        }
    }
    return await resolveUserNames(unique, lookup: lookup)
}

/// `resolveSenderNames` for user ids already collected: one lookup each, in no particular order.
internal func resolveUserNames(_ ids: Set<Int64>, lookup: (Int64) async throws -> String) async -> [Int64: String] {
    var names: [Int64: String] = [:]
    for id in ids {
        let user = (try? await lookup(id)).flatMap {
            try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
        }
        names[id] = senderDisplayName(firstName: (user?["first_name"] as? String) ?? "",
                                      lastName: (user?["last_name"] as? String) ?? "", userId: id)
    }
    return names
}

/// A user's display name wherever messages are written with one: first and last name joined by a
/// space, an empty part left out, and `User <id>` when nothing is left.
internal func senderDisplayName(firstName: String, lastName: String, userId: Int64) -> String {
    let full = [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
    return full.isEmpty ? "User \(userId)" : full
}

internal func userIdFromSender(_ sender: [String: Any]) -> Int64? {
    if let n = sender["user_id"] as? NSNumber { return n.int64Value }
    return nil
}

/// Render messages as Markdown per the output format contract.
internal func formatMarkdown(
    messages: [[String: Any]],
    senderNames: [Int64: String],
    selfLabel: String,
    chatTitle: String,
    chatId: Int64,
    sinceDate: Foundation.Date?,
    untilDate: Foundation.Date?,
    exportedAt: Foundation.Date
) -> String {
    var out = "# 對話：\(chatTitle) (chat_id=\(chatId))\n"

    let isoNow = DateFormatter.exportTimestamp.string(from: exportedAt)
    var meta: [String] = ["匯出時間：\(isoNow)", "訊息數：\(messages.count)"]
    if let s = sinceDate {
        meta.append("since \(DateFormatter.isoDay.string(from: s))")
    }
    if let u = untilDate {
        meta.append("until \(DateFormatter.isoDay.string(from: u))")
    }
    out += meta.joined(separator: "　") + "\n\n---\n\n"

    // Group messages by local calendar day. Sort oldest → newest.
    let grouped = groupMessagesByDay(messages)
    let sortedDays = grouped.keys.sorted()

    for day in sortedDays {
        out += "## \(day)\n\n"
        let dayMessages = grouped[day] ?? []
        // Within a day, sort oldest → newest (messages come newest-first from TDLib).
        let sorted = dayMessages.sorted {
            (messageDate($0) ?? Foundation.Date()) < (messageDate($1) ?? Foundation.Date())
        }
        for msg in sorted {
            out += renderSingleMessage(msg, senderNames: senderNames, selfLabel: selfLabel)
        }
        out += "\n"
    }

    return out
}

internal func groupMessagesByDay(_ messages: [[String: Any]]) -> [String: [[String: Any]]] {
    var result: [String: [[String: Any]]] = [:]
    for msg in messages {
        guard let date = messageDate(msg) else { continue }
        let key = DateFormatter.isoDay.string(from: date)
        result[key, default: []].append(msg)
    }
    return result
}

internal func renderSingleMessage(
    _ msg: [String: Any],
    senderNames: [Int64: String],
    selfLabel: String
) -> String {
    guard let date = messageDate(msg) else { return "" }
    let hm = DateFormatter.hourMinute.string(from: date)
    let isOutgoing = (msg["is_outgoing"] as? Bool) ?? false
    let senderLabel: String
    if isOutgoing {
        senderLabel = selfLabel
    } else if let sender = msg["sender"] as? [String: Any],
              let uid = userIdFromSender(sender) {
        senderLabel = senderNames[uid] ?? "User \(uid)"
    } else {
        senderLabel = "Unknown"
    }

    let body = messageBody(msg)
    return "**\(hm) \(senderLabel)**：\n\(body)\n\n"
}

/// Produce the rendered body for a message dict: either its text, or a placeholder
/// such as `[photo]`, `[voice]`, `[video]` for non-text media types, followed by the
/// message's detail as `MessageBody` defines it: its caption (#70), or a poll's question and
/// options, a sticker's emoji, a location's coordinates (#82). `MessageBody` also writes a message
/// of type `other` whole, by its `content_type` (#122). TDLib writes an empty caption
/// when there is none, so an empty string counts as no caption.
internal func messageBody(_ msg: [String: Any]) -> String {
    let placeholder: String
    switch (msg["type"] as? String) ?? "other" {
    case "text": placeholder = ""   // MessageBody.render writes the text itself
    case "photo": placeholder = "[photo]"
    case "video": placeholder = "[video]"
    case "voice_note": placeholder = "[voice]"
    case "video_note": placeholder = "[video_note]"
    case "sticker": placeholder = "[sticker]"
    case "document": placeholder = "[document]"
    case "location": placeholder = "[location]"
    case "animation": placeholder = "[animation]"
    case "poll": placeholder = "[poll]"
    case "audio": placeholder = "[audio]"
    default: placeholder = "[other]"
    }
    return MessageBody.render(msg, placeholder: placeholder)
}

internal func buildSummaryJSON(
    path: String,
    messages: [[String: Any]],
    senderNames: [Int64: String],
    sinceDate: Foundation.Date?,
    untilDate: Foundation.Date?,
    isSecretChat: Bool,
    unsentSkipped: Int = 0
) -> String {
    var summary: [String: Any] = [
        "path": path,
        "message_count": messages.count,
        "senders": senderNames.map { ["user_id": $0.key, "display_name": $0.value] },
    ]
    var dateRange: [String: Any] = [:]
    if let s = sinceDate { dateRange["since"] = DateFormatter.isoDay.string(from: s) }
    if let u = untilDate { dateRange["until"] = DateFormatter.isoDay.string(from: u) }
    summary["date_range"] = dateRange
    if unsentSkipped > 0 { summary["unsent_messages_skipped"] = unsentSkipped }
    if isSecretChat {
        summary["warning"] = "Secret chat history is device-local; this export is partial. "
            + "Messages not synced to this device cannot be retrieved."
    }
    let data = (try? JSONOutput.data(summary)) ?? Data()
    return String(data: data, encoding: .utf8) ?? "{}"
}

// MARK: - DateFormatter cache (avoid repeated construction in hot paths)

/// Gregorian and `en_US_POSIX`, whatever the Region: the Region's calendar
/// would print era years (Japanese `0008-04-17`) and its digits native
/// numerals (`٢٠٢٦`), and the day sections are ordered by these strings (#84).
/// The locale is what fixes the digits; the calendar alone does not.
extension DateFormatter {
    static let isoDay = exportFormatter("yyyy-MM-dd")
    static let hourMinute = exportFormatter("HH:mm")
    static let exportTimestamp = exportFormatter("yyyy-MM-dd HH:mm:ss")

    private static func exportFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        f.timeZone = TimeZone.current
        return f
    }
}
