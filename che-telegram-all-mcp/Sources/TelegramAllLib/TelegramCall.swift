import Foundation

/// A parameter of a `TelegramCall` that breaks a rule; the message names it.
public struct TelegramCallError: Error, LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

/// The rules for the parameters of the calls below. The MCP server checks them when a tool is called, and the sync
/// process checks them again before it runs the call (PsychQuant/che-msg#216).
public enum TelegramCallRules {
    /// How long a send may wait for its results, in seconds.
    public static let timeoutRange = 1...1800

    public static func timeout(_ seconds: Int) throws {
        guard timeoutRange.contains(seconds) else {
            throw TelegramCallError(message: "timeout_seconds must be between 1 and 1800; got \(seconds)")
        }
    }

    /// A limit above the cap should use pagination: some lists take one TDLib request for each entry (#25).
    public static func limit(_ value: Int) throws {
        guard value > 0 else { throw TelegramCallError(message: "limit must be positive; got \(value)") }
        guard value <= 10_000 else {
            throw TelegramCallError(message: "limit exceeds 10_000 cap; got \(value). Use pagination instead of a single large request.")
        }
    }

    public static func ids(_ ids: [Int64], _ name: String) throws {
        if ids.isEmpty { throw TelegramCallError(message: "\(name) is required") }
    }

    public static func paths(_ paths: [String]) throws {
        if paths.isEmpty { throw TelegramCallError(message: "paths is required: an array of 1 or more absolute file paths") }
    }
}

/// What a `TelegramCall` needs of TDLib. `TDLibClient` is the one the tools use.
public protocol TelegramCallClient: Sendable {
    func sendMessage(chatId: Int64, text: String, replyToMessageId: Int64?, timeout: Duration) async throws -> String
    func sendFiles(chatId: Int64, files: [CheckedFile], kind: SendKind, caption: String?, replyToMessageId: Int64?,
                   timeout: Duration) async throws -> SendReport
    func editMessage(chatId: Int64, messageId: Int64, text: String) async throws -> String
    func deleteMessages(chatId: Int64, messageIds: [Int64], revoke: Bool) async throws -> String
    func forwardMessages(chatId: Int64, fromChatId: Int64, messageIds: [Int64], timeout: Duration) async throws -> String
    func pinMessage(chatId: Int64, messageId: Int64, disableNotification: Bool) async throws -> String
    func unpinMessage(chatId: Int64, messageId: Int64) async throws -> String
    func setChatTitle(chatId: Int64, title: String) async throws -> String
    func setChatDescription(chatId: Int64, description: String) async throws -> String
    func markAsRead(chatId: Int64, messageIds: [Int64]) async throws -> String
    func createGroup(title: String, userIds: [Int64]) async throws -> String
    func addChatMember(chatId: Int64, userId: Int64) async throws -> String
    func getMe() async throws -> String
    func getUser(userId: Int64) async throws -> String
    func getContacts(limit: Int) async throws -> String
    func getChat(chatId: Int64) async throws -> String
    func getChatMembers(chatId: Int64, limit: Int) async throws -> String
}

extension TDLibClient: TelegramCallClient {}

/// The tools that ask TDLib for one thing with typed fields and return its answer (PsychQuant/che-msg#216). The
/// server runs such a call with its own TDLib, or hands it to the sync process while that process holds TDLib.
///
/// A closed list: a case is added for a tool that may be handed over, never for one that logs in or out. The names
/// of the cases and fields are what crosses the socket, in snake case, and the two ends can be of different
/// versions. An older process skips a field it does not know without a word, so a call that gets a new field or a
/// new meaning gets a new case.
///
/// `protectedDirectories` are directories whose files may not be sent, besides those `SendFileCheck` knows itself:
/// the ones only the session's environment names. They can forbid a file and never allow one.
public enum TelegramCall: Codable, Equatable, Sendable {
    case sendMessage(chatId: Int64, text: String, replyToMessageId: Int64?, timeoutSeconds: Int)
    case sendDocument(chatId: Int64, paths: [String], caption: String?, replyToMessageId: Int64?, timeoutSeconds: Int,
                      protectedDirectories: [String])
    case sendPhoto(chatId: Int64, paths: [String], caption: String?, replyToMessageId: Int64?, timeoutSeconds: Int, compress: Bool,
                   protectedDirectories: [String])
    case editMessage(chatId: Int64, messageId: Int64, text: String)
    case deleteMessages(chatId: Int64, messageIds: [Int64], revoke: Bool)
    case forwardMessages(chatId: Int64, fromChatId: Int64, messageIds: [Int64], timeoutSeconds: Int)
    case pinMessage(chatId: Int64, messageId: Int64, disableNotification: Bool)
    case unpinMessage(chatId: Int64, messageId: Int64)
    case setChatTitle(chatId: Int64, title: String)
    case setChatDescription(chatId: Int64, description: String)
    case markAsRead(chatId: Int64, messageIds: [Int64])
    case createGroup(title: String, userIds: [Int64])
    case addChatMember(chatId: Int64, userId: Int64)
    case getMe
    case getUser(userId: Int64)
    case getContacts(limit: Int)
    case getChat(chatId: Int64)
    case getChatMembers(chatId: Int64, limit: Int)

    /// Whether `name`, as a decoder reads it from the socket, is one of these calls.
    static func isKnown(_ name: String) -> Bool { CodingKeys(stringValue: name) != nil }

    /// False for the calls that only read, which can be repeated without harm.
    public var changesTelegram: Bool {
        switch self {
        case .getMe, .getUser, .getContacts, .getChat, .getChatMembers: return false
        case .sendMessage, .sendDocument, .sendPhoto, .editMessage, .deleteMessages, .forwardMessages, .pinMessage,
             .unpinMessage, .setChatTitle, .setChatDescription, .markAsRead, .createGroup, .addChatMember: return true
        }
    }

    /// The call itself when it keeps the rules for its parameters.
    public func checked() throws -> TelegramCall {
        switch self {
        case .sendMessage(_, _, _, let timeout):
            try TelegramCallRules.timeout(timeout)
        case .sendDocument(_, let paths, _, _, let timeout, _), .sendPhoto(_, let paths, _, _, let timeout, _, _):
            try TelegramCallRules.paths(paths)
            try TelegramCallRules.timeout(timeout)
        case .forwardMessages(_, _, let messageIds, let timeout):
            try TelegramCallRules.ids(messageIds, "message_ids")
            try TelegramCallRules.timeout(timeout)
        case .deleteMessages(_, let messageIds, _), .markAsRead(_, let messageIds):
            try TelegramCallRules.ids(messageIds, "message_ids")
        case .createGroup(_, let userIds):
            try TelegramCallRules.ids(userIds, "user_ids")
        case .getContacts(let limit), .getChatMembers(_, let limit):
            try TelegramCallRules.limit(limit)
        case .editMessage, .pinMessage, .unpinMessage, .setChatTitle, .setChatDescription, .addChatMember, .getMe,
             .getUser, .getChat:
            break
        }
        return self
    }

    /// The files to send, looked at by `SendFileCheck`; none for every other call.
    @discardableResult
    public func checkedFiles() throws -> [CheckedFile] {
        switch self {
        case .sendDocument(_, let paths, _, _, _, let protected), .sendPhoto(_, let paths, _, _, _, _, let protected):
            return try SendFileCheck.check(paths, alsoProtected: protected)
        default: return []
        }
    }

    /// Asks `client` once; the tool's own result. Files are looked at right before that.
    public func run(on client: some TelegramCallClient) async throws -> String {
        switch self {
        case .sendMessage(let chatId, let text, let replyTo, let timeout):
            return try await client.sendMessage(chatId: chatId, text: text, replyToMessageId: replyTo, timeout: .seconds(timeout))
        case .sendDocument(let chatId, _, let caption, let replyTo, let timeout, _):
            return try await client.sendFiles(chatId: chatId, files: try checkedFiles(), kind: .document, caption: caption,
                                              replyToMessageId: replyTo, timeout: .seconds(timeout)).json()
        case .sendPhoto(let chatId, _, let caption, let replyTo, let timeout, let compress, _):
            return try await client.sendFiles(chatId: chatId, files: try checkedFiles(), kind: .photo(compress: compress),
                                              caption: caption, replyToMessageId: replyTo, timeout: .seconds(timeout)).json()
        case .editMessage(let chatId, let messageId, let text):
            return try await client.editMessage(chatId: chatId, messageId: messageId, text: text)
        case .deleteMessages(let chatId, let messageIds, let revoke):
            return try await client.deleteMessages(chatId: chatId, messageIds: messageIds, revoke: revoke)
        case .forwardMessages(let chatId, let fromChatId, let messageIds, let timeout):
            return try await client.forwardMessages(chatId: chatId, fromChatId: fromChatId, messageIds: messageIds,
                                                    timeout: .seconds(timeout))
        case .pinMessage(let chatId, let messageId, let silent):
            return try await client.pinMessage(chatId: chatId, messageId: messageId, disableNotification: silent)
        case .unpinMessage(let chatId, let messageId):
            return try await client.unpinMessage(chatId: chatId, messageId: messageId)
        case .setChatTitle(let chatId, let title):
            return try await client.setChatTitle(chatId: chatId, title: title)
        case .setChatDescription(let chatId, let description):
            return try await client.setChatDescription(chatId: chatId, description: description)
        case .markAsRead(let chatId, let messageIds):
            return try await client.markAsRead(chatId: chatId, messageIds: messageIds)
        case .createGroup(let title, let userIds):
            return try await client.createGroup(title: title, userIds: userIds)
        case .addChatMember(let chatId, let userId):
            return try await client.addChatMember(chatId: chatId, userId: userId)
        case .getMe:
            return try await client.getMe()
        case .getUser(let userId):
            return try await client.getUser(userId: userId)
        case .getContacts(let limit):
            return try await client.getContacts(limit: limit)
        case .getChat(let chatId):
            return try await client.getChat(chatId: chatId)
        case .getChatMembers(let chatId, let limit):
            return try await client.getChatMembers(chatId: chatId, limit: limit)
        }
    }
}
