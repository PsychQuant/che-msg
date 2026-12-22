import TDLibKit

/// The requests behind `searchChats`; `findChats` decides which of them are made (#100).
extension TDLibClient: ChatSearchSource {
    func tdlibSearch(query: String, limit: Int) async throws -> [Int64] {
        try await tdlibCall { try await openClient.searchChats(limit: limit, query: query) }.chatIds
    }

    func listedChatIds(archived: Bool, limit: Int) async throws -> [Int64] {
        let list: ChatList = archived ? .chatListArchive : .chatListMain
        return try await tdlibCall { try await openClient.getChats(chatList: list, limit: limit) }.chatIds
    }

    func searchedChat(id: Int64) async throws -> Chat {
        try await tdlibCall { try await openClient.getChat(chatId: id) }
    }

    func personalNames(of chat: Chat) async -> ChatNames? {
        let userId: Int64
        switch chat.type {
        case .chatTypePrivate(let type): userId = type.userId
        case .chatTypeSecret(let type): userId = type.userId
        case .chatTypeBasicGroup, .chatTypeSupergroup: return nil
        }
        do {
            let user = try await tdlibCall { try await openClient.getUser(userId: userId) }
            return ChatNames(title: chat.title, person: (first: user.firstName, last: user.lastName),
                             usernames: user.usernames?.activeUsernames ?? [])
        } catch {
            return ChatNames(title: chat.title)
        }
    }
}
