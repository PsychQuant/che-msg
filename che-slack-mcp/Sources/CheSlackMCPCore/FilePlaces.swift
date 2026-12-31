import SlackWebLib

/// Tells whether a file is in a channel or only in direct messages (spec:
/// slack-files, "Direct messages in a file list"). An id counts as a
/// channel only when Slack says so about the id itself; the field it stands
/// in proves nothing, because Slack does not document where a group direct
/// message comes.
struct FilePlaces {
    enum Place { case channel, directMessage, undetermined }

    /// `conversations.info` requests of one call. Our own choice: about two
    /// minutes at the 50 a minute Slack documents.
    static let maxQuestions = 100

    let client: SlackWebClient
    let credential: SlackCredential

    /// What is known by id: true for a direct message, false for a channel.
    private var isDirect: [String: Bool]?
    /// The ids asked about, whatever the answer.
    private var asked: Set<String> = []

    init(client: SlackWebClient, credential: SlackCredential) {
        self.client = client
        self.credential = credential
    }

    /// A file in a channel is a channel's file, wherever else it is.
    mutating func place(of file: SlackListedFile) async throws -> Place {
        try await readConversations()
        let ids = file.conversationIDs
        if ids.contains(where: { isDirect?[$0] == false }) { return .channel }
        // An id only in `ims` is not asked about: the field can put a file
        // on no other side than the one that is left out.
        var undetermined = ids.isEmpty
        for id in file.channels + file.groups {
            switch try await isDirectMessage(id) {
            case false?: return .channel
            case true?: break
            case nil: undetermined = true
            }
        }
        return undetermined ? .undetermined : .directMessage
    }

    /// The user's own conversations, asked for once. The list lacks
    /// archived ones and may be cut short, so an id missing from it says
    /// nothing. An error ends the call.
    private mutating func readConversations() async throws {
        guard isDirect == nil else { return }
        let listed = try await client.userConversations(credential: credential).conversations
        isDirect = Dictionary(listed.compactMap { one in one.isDirect.map { (one.id, $0) } }) { $0 || $1 }
    }

    /// Asks about an id not known yet, once. Nil when Slack answers with an
    /// error or does not say what it is, and past `maxQuestions`; any other
    /// error ends the call.
    private mutating func isDirectMessage(_ id: String) async throws -> Bool? {
        if let known = isDirect?[id] { return known }
        guard !asked.contains(id), asked.count < Self.maxQuestions, ToolArguments.isSlackID(id) else { return nil }
        asked.insert(id)
        do {
            let answer = try await client.conversationInfo(id: id, credential: credential)
            guard answer.id == id, let direct = answer.isDirect else { return nil }
            isDirect?[id] = direct
            return direct
        } catch SlackError.slackError {
            return nil
        }
    }
}

/// The files left out because it cannot be told whether they are only in
/// direct messages, for the answers of `list_files` and `save_files`.
struct UndeterminedFiles {
    /// Ids named in one answer.
    static let shown = 1000

    private(set) var count = 0
    private(set) var ids: [String] = []

    mutating func add(_ file: SlackListedFile) {
        count += 1
        if ids.count < Self.shown, ToolArguments.isSlackID(file.id) { ids.append(file.id) }
    }

    /// Nil when there are none.
    var shownIDs: [String]? { ids.isEmpty ? nil : ids }
    var note: String? {
        guard count > 0 else { return nil }
        return "Slack does not say whether the files in undetermined_file_ids are shared only in direct messages, so they "
            + "were left out; to have them, set include_direct_messages, or give their ids to save_files as file_ids."
    }
}
