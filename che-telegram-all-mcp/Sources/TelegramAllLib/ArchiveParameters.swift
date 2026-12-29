import Foundation

/// A parameter of an archive or a media download that breaks a rule; the message names it.
public struct ArchiveParameterError: Error, LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

/// The rules for the parameters of `archive_chat_to_markdown` and `download_message_media`
/// (telegram-chat-archive, "Archive tool parameters"). The MCP server checks them when a tool is called, and the
/// sync process checks them again before it runs the request (PsychQuant/che-msg#62).
public enum ArchiveParameters {
    /// The archive root `output_dir`. Relative paths are refused rather than resolved against a working directory
    /// the caller cannot see, and so is a root in which the chat's directory is inside a `.claude` directory
    /// (#151). The reason comes first and the path last: a long error is cut off at its end.
    public static func outputDirectory(_ path: String, chatId: Int64) throws -> URL {
        guard path.hasPrefix("/") else {
            throw ArchiveParameterError(message: "output_dir must be an absolute path; got \"\(path)\"")
        }
        let outputDir = URL(fileURLWithPath: path).standardizedFileURL
        guard let inside = ArchiveLocation.insideClaudeDirectory(outputDir.appendingPathComponent(String(chatId))) else {
            return outputDir
        }
        let leads = inside == .asGiven ? "is inside" : "leads into"
        throw ArchiveParameterError(message: "output_dir \(leads) a .claude directory, where Claude Code loads .md files as "
                                    + "instructions; an archive is text other people wrote; choose a directory outside .claude; "
                                    + "got \"\(outputDir.path)\"")
    }

    /// `utc_offset` in seconds east of UTC.
    public static func offsetSeconds(_ text: String) throws -> Int {
        guard let seconds = ArchiveDayFile.offsetSeconds(text) else {
            throw ArchiveParameterError(message: "utc_offset must be +HH:MM or -HH:MM, at most 18:00 either way; got \"\(text)\"")
        }
        return seconds
    }

    public static func notNegative(_ value: Int64?, _ name: String) throws {
        if let value, value < 0 { throw ArchiveParameterError(message: "\(name) must not be negative; got \(value)") }
    }

    public static func positive(_ value: Int64, _ name: String) throws {
        guard value > 0 else { throw ArchiveParameterError(message: "\(name) must be positive; got \(value)") }
    }

    public static func notAMessageId(_ name: String, item: Int) -> ArchiveParameterError {
        ArchiveParameterError(message: "\(name) must hold positive integer message ids; item \(item) is not one")
    }
}
