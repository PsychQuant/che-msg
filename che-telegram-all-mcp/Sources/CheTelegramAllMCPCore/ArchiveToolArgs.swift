import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

/// Arguments of `archive_chat_to_markdown` and `download_message_media` (PsychQuant/che-msg#69).
/// Every refusal is a `HandlerArgError` naming the argument, raised before anything is read
/// or written.

internal struct DownloadMediaArgs: Equatable {
    let chatId: Int64
    let messageId: Int64
    let outputDir: URL
}

/// `archive_chat_to_markdown` arguments as an archive request. Without `utc_offset` the request
/// holds the server's offset at `now` in `timeZone`, for a first archive; the archiver replaces it by
/// the one the chat's day files record (#150). `since_date` is midnight at the request's offset and
/// moves with it, so "a day" means the same thing as in the day files.
internal func parseArchiveChatArgs(_ args: [String: Value], now: Date = Date(),
                                   timeZone: TimeZone = .current) throws -> ChatArchiver.Request {
    let chatId = try requiredInt64(args, "chat_id")
    let outputDir = try archiveDirectoryArg(args, chatId: chatId)
    let afterMessageId = try int64ArgValueStrict(args, "after_message_id")
    try argumentRule { try ArchiveParameters.notNegative(afterMessageId, "after_message_id") }
    let utcOffset: String
    let givenOffset = try utcOffsetArg(args)?.text
    if let given = givenOffset {
        utcOffset = given
    } else {
        utcOffset = formatUTCOffset(timeZone.secondsFromGMT(for: now))
    }
    let since = try optionalStringArg(args, "since_date").map { try archiveDay($0, utcOffset: utcOffset) }
    let maxMediaBytes = try int64ArgValueStrict(args, "max_media_bytes")
    try argumentRule { try ArchiveParameters.notNegative(maxMediaBytes, "max_media_bytes") }
    return ChatArchiver.Request(chatId: chatId, outputDir: outputDir, afterMessageId: afterMessageId, since: since,
                                utcOffset: utcOffset, maxMediaBytes: maxMediaBytes,
                                retryMediaMessageIds: try messageIdListArg(args, "retry_media_message_ids"),
                                prefersRecordedOffset: givenOffset == nil)
}

internal func parseDownloadMediaArgs(_ args: [String: Value]) throws -> DownloadMediaArgs {
    let chatId = try requiredInt64(args, "chat_id")
    let messageId = try requiredInt64(args, "message_id")
    try argumentRule { try ArchiveParameters.positive(messageId, "message_id") }
    return DownloadMediaArgs(chatId: chatId, messageId: messageId, outputDir: try archiveDirectoryArg(args, chatId: chatId))
}

/// `+HH:MM` / `-HH:MM` for `seconds` east of UTC.
internal func formatUTCOffset(_ seconds: Int) -> String {
    let minutes = abs(seconds) / 60
    return String(format: "%@%02d:%02d", seconds < 0 ? "-" : "+", minutes / 60, minutes % 60)
}

/// The argument `utc_offset`, as given and in seconds east of UTC; nil when absent or null.
internal func utcOffsetArg(_ args: [String: Value]) throws -> (text: String, seconds: Int)? {
    guard let given = try optionalStringArg(args, "utc_offset") else { return nil }
    return (given, try argumentRule { try ArchiveParameters.offsetSeconds(given) })
}

/// A string argument, nil when absent or null, refused when it is another type.
internal func optionalStringArg(_ args: [String: Value], _ key: String) throws -> String? {
    guard let raw = args[key] else { return nil }
    if case .null = raw { return nil }
    guard let text = raw.stringValue else { throw HandlerArgError(message: "\(key) must be a string") }
    return text
}

/// The archive root `output_dir`, checked for the chat it will hold (`ArchiveParameters.outputDirectory`).
private func archiveDirectoryArg(_ args: [String: Value], chatId: Int64) throws -> URL {
    guard let path = try optionalStringArg(args, "output_dir") else { throw HandlerArgError(message: "output_dir is required") }
    return try argumentRule { try ArchiveParameters.outputDirectory(path, chatId: chatId) }
}

/// A rule the sync process checks too (#62), its error as that of a tool argument.
internal func argumentRule<T>(_ check: () throws -> T) throws -> T {
    do {
        return try check()
    } catch let error as ArchiveParameterError {
        throw HandlerArgError(message: error.message)
    } catch let error as TelegramCallError {
        throw HandlerArgError(message: error.message)
    }
}

/// Midnight of `text` (`YYYY-MM-DD`, a real calendar date) at `utcOffset`.
private func archiveDay(_ text: String, utcOffset: String) throws -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: ArchiveDayFile.offsetSeconds(utcOffset) ?? 0)
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.isLenient = false
    guard let date = formatter.date(from: text), formatter.string(from: date) == text else {
        throw HandlerArgError(message: "since_date must be a date in the form YYYY-MM-DD; got \"\(text)\"")
    }
    return date
}

/// A list of positive message ids, nil when absent or null.
private func messageIdListArg(_ args: [String: Value], _ key: String) throws -> [Int64]? {
    guard let raw = args[key] else { return nil }
    if case .null = raw { return nil }
    guard let items = raw.arrayValue else { throw HandlerArgError(message: "\(key) must be a list of message ids") }
    return try items.enumerated().map { index, item in
        guard let id = wholeNumber(item), id > 0 else {
            throw HandlerArgError(message: ArchiveParameters.notAMessageId(key, item: index).message)
        }
        return Int64(id)
    }
}
