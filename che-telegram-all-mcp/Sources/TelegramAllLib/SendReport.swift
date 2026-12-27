import Foundation

/// The per-file report of `send_document` / `send_photo` (#116): one entry
/// per input path in input order, and a count of each status. A call whose
/// sends were issued is reported this way also when some files failed.
public struct SendReport: Encodable, Equatable, Sendable {
    public struct ErrorEntry: Encodable, Equatable, Sendable {
        public let code: Int
        public let message: String
    }

    public struct FileEntry: Encodable, Equatable, Sendable {
        public let path: String
        public let status: String
        public let sentAs: String
        public let messageId: Int64?
        public let fallbackReason: String?
        /// How long the file waited for the rate limit before it was sent again (#181).
        public let waitedSeconds: Int?
        public let error: ErrorEntry?
        public let note: String?

        enum CodingKeys: String, CodingKey {
            case path, status, sentAs = "sent_as", messageId = "message_id"
            case fallbackReason = "fallback_reason", waitedSeconds = "waited_seconds", error, note
        }
    }

    public struct Summary: Encodable, Equatable, Sendable {
        public let sent: Int
        public let failed: Int
        public let deleted: Int
        public let unconfirmed: Int
    }

    public let chatId: Int64
    public let files: [FileEntry]
    public let summary: Summary

    enum CodingKeys: String, CodingKey {
        case chatId = "chat_id", files, summary
    }

    /// The note on a file without a result at the timeout.
    public static let unconfirmedNote = "still uploading or already sent; check the chat before sending again"

    /// The report for `files` from `outcomes`, keyed by each file's input
    /// index; a file without an outcome is `unconfirmed`. `waited` has the
    /// seconds of the files that were sent again.
    public static func make(chatId: Int64, files: [PlannedFile], outcomes: [Int: SendOutcome],
                            waited: [Int: Int] = [:]) -> SendReport {
        let entries = files.sorted { $0.index < $1.index }.map { file -> FileEntry in
            let outcome = outcomes[file.index] ?? .unconfirmed
            var status = "unconfirmed", messageId: Int64?, error: ErrorEntry?, note: String?
            switch outcome {
            case .sent(let id): status = "sent"; messageId = id
            case .failed(let code, let message): status = "failed"; error = ErrorEntry(code: code, message: message)
            case .deleted: status = "deleted"
            case .unconfirmed: note = unconfirmedNote
            }
            return FileEntry(path: file.path, status: status, sentAs: file.form.rawValue, messageId: messageId,
                             fallbackReason: file.fallbackReason?.rawValue, waitedSeconds: waited[file.index],
                             error: error, note: note)
        }
        func count(_ status: String) -> Int { entries.filter { $0.status == status }.count }
        return SendReport(chatId: chatId, files: entries,
                          summary: Summary(sent: count("sent"), failed: count("failed"),
                                           deleted: count("deleted"), unconfirmed: count("unconfirmed")))
    }

    /// The error of a file whose group was not sent because sending had stopped before it.
    public static let notSentMessage = "Not sent: sending stopped at an earlier file of this call."
    /// The error of a file whose group was not sent because the call had been cancelled.
    public static let cancelledMessage = "Not sent: the call was cancelled."

    /// The outcomes when sending stops at the first of `groups`: `outcome` for its files, and
    /// `failed` with `notSentMessage` for those of the groups after it.
    public static func stopped(at groups: ArraySlice<SendGroup>, _ outcome: SendOutcome) -> [Int: SendOutcome] {
        let later = groups.dropFirst().flatMap(\.files).map { ($0.index, SendOutcome.failed(code: 0, message: notSentMessage)) }
        return Dictionary(uniqueKeysWithValues: (groups.first?.files ?? []).map { ($0.index, outcome) } + later)
    }

    /// The report as JSON, keys sorted.
    public func json() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else {
            return #"{"error":"report could not be encoded"}"#
        }
        return text
    }
}
