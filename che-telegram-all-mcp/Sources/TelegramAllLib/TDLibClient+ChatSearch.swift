@preconcurrency import TDLibKit

/// The requests behind `searchChats`; `findChats` decides which of them are made (#100). What they ask
/// for and what is read from the answers is below, apart from the requests, which need a TDLib session.
extension TDLibClient: ChatSearchSource {
    func tdlibSearch(query: String, limit: Int) async throws -> [Int64] {
        try await tdlibCall { try await openClient.searchChats(limit: limit, query: query) }.chatIds
    }

    func listedChatIds(archived: Bool, limit: Int) async throws -> [Int64] {
        try await tdlibCall { try await openClient.getChats(chatList: ChatList(archived: archived), limit: limit) }.chatIds
    }

    func searchedChat(id: Int64) async throws -> Chat {
        try await tdlibCall { try await openClient.getChat(chatId: id) }
    }

    func personalNames(of chat: Chat) async -> ChatNames? {
        guard let userId = chat.type.personUserId else { return nil }
        let user = try? await tdlibCall { try await openClient.getUser(userId: userId) }
        return ChatNames(title: chat.title, user: user)
    }
}

extension ChatList {
    init(archived: Bool) { self = archived ? .chatListArchive : .chatListMain }
}

extension ChatType {
    /// The user a private or secret chat is with; nil for groups and channels.
    var personUserId: Int64? {
        switch self {
        case .chatTypePrivate(let type): return type.userId
        case .chatTypeSecret(let type): return type.userId
        case .chatTypeBasicGroup, .chatTypeSupergroup: return nil
        }
    }
}

extension ChatNames {
    /// The names of a chat with `user`; only the title when the user could not be read.
    init(title: String, user: User?) {
        self.init(title: title, person: user.map { (first: $0.firstName, last: $0.lastName) },
                  usernames: user?.usernames?.activeUsernames ?? [])
    }
}
