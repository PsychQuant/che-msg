import TelegramAllLib

/// Plays TDLib for a `TelegramCall`: writes down what it is asked for, and answers with it or with `error`.
final class TDLibStandIn: TelegramCallClient, @unchecked Sendable {
    private(set) var asked: [String] = []
    var error: Error?
    func forget() { asked = [] }

    private func answer(_ parts: Any?...) throws -> String {
        asked.append(parts.map { $0.map { "\($0)" } ?? "nil" }.joined(separator: " "))
        if let error { throw error }
        return #"{"asked":"\#(asked.count)"}"#
    }

    func sendMessage(chatId: Int64, text: String, replyToMessageId: Int64?, timeout: Duration) async throws -> String {
        try answer("sendMessage", chatId, text, replyToMessageId, timeout)
    }
    func sendFiles(chatId: Int64, files: [CheckedFile], kind: SendKind, caption: String?, replyToMessageId: Int64?,
                   timeout: Duration) async throws -> SendReport {
        _ = try answer("sendFiles", chatId, files.map(\.path), kind, caption, replyToMessageId, timeout)
        return SendReport.make(chatId: chatId, files: [], outcomes: [:])
    }
    func editMessage(chatId: Int64, messageId: Int64, text: String) async throws -> String { try answer("editMessage", chatId, messageId, text) }
    func deleteMessages(chatId: Int64, messageIds: [Int64], revoke: Bool) async throws -> String {
        try answer("deleteMessages", chatId, messageIds, revoke)
    }
    func forwardMessages(chatId: Int64, fromChatId: Int64, messageIds: [Int64], timeout: Duration) async throws -> String {
        try answer("forwardMessages", chatId, fromChatId, messageIds, timeout)
    }
    func pinMessage(chatId: Int64, messageId: Int64, disableNotification: Bool) async throws -> String {
        try answer("pinMessage", chatId, messageId, disableNotification)
    }
    func unpinMessage(chatId: Int64, messageId: Int64) async throws -> String { try answer("unpinMessage", chatId, messageId) }
    func setChatTitle(chatId: Int64, title: String) async throws -> String { try answer("setChatTitle", chatId, title) }
    func setChatDescription(chatId: Int64, description: String) async throws -> String { try answer("setChatDescription", chatId, description) }
    func markAsRead(chatId: Int64, messageIds: [Int64]) async throws -> String { try answer("markAsRead", chatId, messageIds) }
    func createGroup(title: String, userIds: [Int64]) async throws -> String { try answer("createGroup", title, userIds) }
    func addChatMember(chatId: Int64, userId: Int64) async throws -> String { try answer("addChatMember", chatId, userId) }
    func getMe() async throws -> String { try answer("getMe") }
    func getUser(userId: Int64) async throws -> String { try answer("getUser", userId) }
    func getContacts(limit: Int) async throws -> String { try answer("getContacts", limit) }
    func getChat(chatId: Int64) async throws -> String { try answer("getChat", chatId) }
    func getChatMembers(chatId: Int64, limit: Int) async throws -> String { try answer("getChatMembers", chatId, limit) }
}
