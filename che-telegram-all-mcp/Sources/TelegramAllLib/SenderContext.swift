import Foundation

/// What `get_chat_history`'s line format needs besides the messages (PsychQuant/che-msg#100): the
/// chat's type and the names of the senders its lines name. TDLib and the local cache each give one;
/// the format itself is written in the MCP layer.
public struct SenderContext: Equatable {
    /// `private`, `basic_group`, `supergroup`, `channel` or `secret`; nil when it cannot be determined.
    public let chatType: String?
    /// By user id. A user who was looked up without success is there as `User <id>`.
    public let userNames: [Int64: String]
    /// By chat id, only the chats whose title is known.
    public let chatTitles: [Int64: String]

    public init(chatType: String?, userNames: [Int64: String], chatTitles: [Int64: String]) {
        self.chatType = chatType
        self.userNames = userNames
        self.chatTitles = chatTitles
    }

    /// False where a line's direction already says who wrote it, or the channel did. A chat of
    /// undetermined type counts as a group: a name too many rather than one missing.
    public var namesSenders: Bool { !["private", "secret", "channel"].contains(chatType) }
}

extension MarkdownExportSource {
    /// The type of `chatId` from TDLib and, when its lines name senders, the names of these: each
    /// user and chat is asked for once, and one that cannot be read falls back instead of failing.
    /// Only the chat itself has to be readable.
    public func senderContext(chatId: Int64, userIds: [Int64], chatIds: [Int64]) async throws -> SenderContext {
        let chat = SenderContext.object(try await getChat(chatId: chatId))
        let typeOnly = SenderContext(chatType: chat["type"] as? String, userNames: [:], chatTitles: [:])
        guard typeOnly.namesSenders else { return typeOnly }
        var titles: [Int64: String] = [:]
        for id in Set(chatIds) {
            // An anonymous admin writes as the group itself, whose title is already here.
            let sender = id == chatId ? chat : SenderContext.object((try? await getChat(chatId: id)) ?? "")
            titles[id] = SenderContext.title(sender["title"] as? String)
        }
        let names = await resolveUserNames(Set(userIds)) { try await getUser(userId: $0) }
        return SenderContext(chatType: typeOnly.chatType, userNames: names, chatTitles: titles)
    }
}

extension LocalTDLibReader {
    /// The same from the chat and user records in the cache.
    public func senderContext(chatId: Int64, userIds: [Int64], chatIds: [Int64]) throws -> SenderContext {
        let cache = try TDLibCacheDatabase(directory: directory)
        let type = try cache.chat(id: chatId).type
        let typeOnly = SenderContext(chatType: type == .unknown ? nil : type.rawValue, userNames: [:], chatTitles: [:])
        guard typeOnly.namesSenders else { return typeOnly }
        var names: [Int64: String] = [:]
        for id in Set(userIds) {
            let name = try cache.userName(id: id)
            names[id] = senderDisplayName(firstName: name?.first ?? "", lastName: name?.last ?? "", userId: id)
        }
        var titles: [Int64: String] = [:]
        for id in Set(chatIds) { titles[id] = SenderContext.title(try cache.chat(id: id).title) }
        return SenderContext(chatType: typeOnly.chatType, userNames: names, chatTitles: titles)
    }
}

extension SenderContext {
    /// An empty title is no title.
    fileprivate static func title(_ title: String?) -> String? { title.flatMap { $0.isEmpty ? nil : $0 } }

    fileprivate static func object(_ json: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:]
    }
}
