import Foundation
import SlackWebLib

/// Reads `files.list` page by page and leaves out what the filter does not
/// want (spec: slack-files, "Files of direct messages").
struct FileListing {
    struct Found {
        let file: SlackListedFile
        /// Slack names no conversation for it, or only ids that may be a
        /// private channel or a group direct message.
        let placeUnknown: Bool
    }

    /// Slack's own default; its documentation gives no maximum.
    static let pageSize = 100

    let client: SlackWebClient
    let credential: SlackCredential
    let filter: FileFilter

    private(set) var walk: SlackFileWalk
    private(set) var directMessageFilesLeftOut = 0
    private(set) var pagesRead = 0
    /// The kinds of the user's conversations, asked for once, when needed.
    private var kinds: [String: SlackConversation.Kind]?

    init(client: SlackWebClient, credential: SlackCredential, filter: FileFilter, from page: Int = 1) {
        self.client = client
        self.credential = credential
        self.filter = filter
        walk = SlackFileWalk(from: page)
    }

    /// The next page's files that are wanted; nil at the end of the list.
    mutating func next() async throws -> [Found]? {
        guard let page = walk.nextPage else { return nil }
        let answer = try await client.filesList(channel: filter.conversationID, page: page, count: Self.pageSize,
                                                credential: credential)
        pagesRead += 1
        let files = walk.take(answer)
        guard filter.leavesDirectMessagesOut, !files.isEmpty else {
            return files.map { Found(file: $0, placeUnknown: false) }
        }
        let kinds = try await conversationKinds()
        var found: [Found] = []
        for file in files {
            switch Self.place(of: file, kinds) {
            case .directMessage: directMessageFilesLeftOut += 1
            case .channel: found.append(Found(file: file, placeUnknown: false))
            case .unknown: found.append(Found(file: file, placeUnknown: true))
            }
        }
        return found
    }

    private mutating func conversationKinds() async throws -> [String: SlackConversation.Kind] {
        if let kinds { return kinds }
        let listed = try await client.userConversations(credential: credential).conversations
        let known = Dictionary(listed.map { ($0.id, $0.kind) }) { first, _ in first }
        kinds = known
        return known
    }

    enum Place { case channel, directMessage, unknown }

    /// A file in a channel is a channel's file, wherever else it is. The
    /// user's own conversation list decides what an id is, because Slack
    /// does not say under which of the three fields a group direct message
    /// comes; without it `channels` holds channels and `ims` direct
    /// messages, and an id in `groups` could be either.
    static func place(of file: SlackListedFile, _ kinds: [String: SlackConversation.Kind]) -> Place {
        let known: (String, Place) -> Place = { id, otherwise in
            kinds[id].map { [.im, .mpim].contains($0) ? .directMessage : .channel } ?? otherwise
        }
        let places = file.channels.map { known($0, .channel) } + file.groups.map { known($0, .unknown) }
            + file.ims.map { known($0, .directMessage) }
        if places.contains(.channel) { return .channel }
        return places.isEmpty || places.contains(.unknown) ? .unknown : .directMessage
    }
}
