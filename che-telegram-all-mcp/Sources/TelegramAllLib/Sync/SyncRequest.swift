import Foundation

/// What another process may ask the sync process to do with its TDLib (telegram-sync-process,
/// PsychQuant/che-msg#62, #216). Closed lists with typed fields: nothing can be asked for that is not a case here or
/// in `TelegramCall`, and nothing here logs in or out. On the socket each is one line of JSON.
public enum SyncRequest: Equatable, Sendable {
    /// `archive_chat_to_markdown`.
    case archive(ChatArchiver.Request)
    /// `download_message_media`.
    case media(chatId: Int64, messageId: Int64, outputDir: URL)
    /// One of the tools that only ask TDLib for something.
    case call(TelegramCall)

    /// Why a line is no request. It never repeats what was sent.
    struct Refusal: Error, Equatable {
        let reason: String
    }

    private static let archiveKind = "archive"
    private static let mediaKind = "media"
    private static let callKind = "call"
    /// The longest line that is taken for a request, in bytes. A request is a handful of fields; the longest are a
    /// text and a list of message ids.
    static let longestLine = 1 << 20
    /// The answer of a process that is older than the kind or the call it is asked for. Processes that are installed
    /// give it as it is here, and the server knows it by this text.
    public static let unknownKind = "the kind of the request is unknown"

    /// Reads a request and checks it under the rules the tools have for their parameters, although the server has
    /// done so: other programs of the user can write to the socket too.
    init(line: Data) throws {
        func fields<Fields: Decodable>(_ type: Fields.Type) throws -> Fields {
            guard let fields = try? decoded(type, from: line) else { throw Refusal(reason: "the request cannot be read") }
            return fields
        }
        switch try fields(KindField.self).kind {
        case Self.archiveKind: self = .archive(try fields(ArchiveFields.self).checked())
        case Self.mediaKind: self = try fields(MediaFields.self).checked()
        case Self.callKind:
            // The decoder of the call skips names it does not know, so they are looked at first. A call of a later
            // version is told apart from one that is broken, so that the server can advise an update.
            let names = try fields(CallNames.self).call.names
            guard names.count == 1 else { throw Refusal(reason: "the request cannot be read") }
            guard TelegramCall.isKnown(names[0]) else { throw Refusal(reason: Self.unknownKind) }
            self = .call(try fields(CallFields.self).call.checked())
        default: throw Refusal(reason: Self.unknownKind)
        }
    }

    func line() throws -> Data {
        switch self {
        case .archive(let request): return try jsonLine(ArchiveFields(request))
        case .media(let chatId, let messageId, let outputDir):
            return try jsonLine(MediaFields(chatId: chatId, messageId: messageId, outputDir: outputDir.path))
        case .call(let call): return try jsonLine(CallFields(call: call))
        }
    }

    /// The rules for `output_dir` that depend on what is on the disk, asked again.
    func checkOutputDirectory() throws {
        switch self {
        case .archive(let request): _ = try ArchiveParameters.outputDirectory(request.outputDir.path, chatId: request.chatId)
        case .media(let chatId, _, let outputDir): _ = try ArchiveParameters.outputDirectory(outputDir.path, chatId: chatId)
        case .call: break
        }
    }

    /// Does what is asked for; the tool's own result.
    func result(archiver: ChatArchiver, downloader: ArchiveMediaDownloading, client: some TelegramCallClient) async throws -> String {
        switch self {
        case .archive(let request):
            return try await archiver.archive(request).manifestJSON()
        case .media(let chatId, let messageId, let outputDir):
            return try await ArchiveMedia.downloadOne(chatId: chatId, messageId: messageId, outputDir: outputDir,
                                                      downloader: downloader)
        case .call(let call):
            return try await call.run(on: client)
        }
    }

    private struct KindField: Decodable { let kind: String }

    private struct ArchiveFields: Codable {
        var kind = SyncRequest.archiveKind
        let chatId: Int64
        let outputDir: String
        let afterMessageId: Int64?
        /// Unix seconds.
        let since: Double?
        let utcOffset: String
        let prefersRecordedOffset: Bool
        let maxMediaBytes: Int64?
        let retryMediaMessageIds: [Int64]?

        init(_ request: ChatArchiver.Request) {
            chatId = request.chatId
            outputDir = request.outputDir.path
            afterMessageId = request.afterMessageId
            since = request.since?.timeIntervalSince1970
            utcOffset = request.utcOffset
            prefersRecordedOffset = request.prefersRecordedOffset
            maxMediaBytes = request.maxMediaBytes
            retryMediaMessageIds = request.retryMediaMessageIds
        }

        func checked() throws -> ChatArchiver.Request {
            let directory = try ArchiveParameters.outputDirectory(outputDir, chatId: chatId)
            try ArchiveParameters.notNegative(afterMessageId, "after_message_id")
            _ = try ArchiveParameters.offsetSeconds(utcOffset)
            try ArchiveParameters.notNegative(maxMediaBytes, "max_media_bytes")
            for (index, id) in (retryMediaMessageIds ?? []).enumerated() where id <= 0 {
                throw ArchiveParameters.notAMessageId("retry_media_message_ids", item: index)
            }
            return ChatArchiver.Request(chatId: chatId, outputDir: directory, afterMessageId: afterMessageId,
                                        since: since.map(Date.init(timeIntervalSince1970:)), utcOffset: utcOffset,
                                        maxMediaBytes: maxMediaBytes, retryMediaMessageIds: retryMediaMessageIds,
                                        prefersRecordedOffset: prefersRecordedOffset)
        }
    }

    private struct MediaFields: Codable {
        var kind = SyncRequest.mediaKind
        let chatId: Int64
        let messageId: Int64
        let outputDir: String

        func checked() throws -> SyncRequest {
            try ArchiveParameters.positive(messageId, "message_id")
            return .media(chatId: chatId, messageId: messageId,
                          outputDir: try ArchiveParameters.outputDirectory(outputDir, chatId: chatId))
        }
    }

    private struct CallFields: Codable {
        var kind = SyncRequest.callKind
        let call: TelegramCall
    }

    /// The names in `call`, without their fields.
    private struct CallNames: Decodable {
        struct Name: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
        struct Call: Decodable {
            let names: [String]
            init(from decoder: Decoder) throws {
                names = try decoder.container(keyedBy: Name.self).allKeys.map(\.stringValue)
            }
        }
        let call: Call
    }
}

/// What the sync process answers, one line of JSON.
public enum SyncAnswer: Codable, Equatable, Sendable {
    /// The tool's result.
    case result(String)
    /// The request ran, or broke a rule for its parameters, and this is the tool's error.
    case failure(String)
    /// The same for an error of TDLib, whose fields the tools show one by one.
    case tdlibError(code: Int, message: String, hint: String?)
    /// Nothing was done.
    case refused(String)

    init(error: Error) {
        switch error {
        case let refusal as SyncRequest.Refusal: self = .refused(refusal.reason)
        case TDLibClient.TDError.tdlibError(let code, let message): self = .tdlibError(code: code, message: message, hint: nil)
        // Their own texts name the next step of a process that opens TDLib itself.
        case TDLibClient.TDError.sessionClosed, TDLibClient.TDError.notAuthenticated:
            self = .failure("The TDLib of the sync process takes no requests now, so the request was not sent. "
                            + "Call auth_status, which says what to do next.")
        case let unknown as TDLibClient.TDError:
            guard case .unknownChat(_, let code, let message) = unknown else { fallthrough }
            self = .tdlibError(code: code, message: message, hint: unknown.hint)
        default: self = .failure(error.localizedDescription)
        }
    }

    init(line: Data) throws { self = try decoded(Self.self, from: line) }

    func line() throws -> Data { try jsonLine(self) }
}

/// JSON escapes every newline in a string, so the one at the end is the only one.
func jsonLine<Fields: Encodable>(_ fields: Fields) throws -> Data {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    return try encoder.encode(fields) + Data("\n".utf8)
}

func decoded<Fields: Decodable>(_ type: Fields.Type, from line: Data) throws -> Fields {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(type, from: line)
}
