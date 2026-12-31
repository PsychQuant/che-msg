import SlackWebLib

/// Tells whether a file is in a channel or only in direct messages (spec:
/// slack-files, "Direct messages in a file list"). An id counts as a
/// channel only when Slack says so about the id itself; the field it stands
/// in proves nothing, because Slack does not document where a group direct
/// message comes. One object serves a whole call.
final class FilePlaces {
    enum Place { case channel, directMessage, undetermined }

    /// `conversations.info` requests of one call. Our own choice: about two
    /// minutes at the 50 a minute Slack documents.
    static let maxQuestions = 100

    let client: SlackWebClient
    let credential: SlackCredential

    /// What Slack said about an id.
    private var kinds: [String: SlackConversation.Kind]?
    /// The ids asked about, whatever the answer.
    private var asked: Set<String> = []

    init(client: SlackWebClient, credential: SlackCredential) {
        self.client = client
        self.credential = credential
    }

    /// A file in a channel is a channel's file, wherever else it is.
    func place(of file: SlackListedFile) async throws -> Place {
        try await readConversations()
        if namesKnownChannel(file) { return .channel }
        // An id only in `ims` is not asked about: the field can put a file
        // on no other side than the one that is left out.
        var undetermined = file.conversationIDs.isEmpty
        for id in file.channels + file.groups {
            switch try await kind(of: id).map(Self.isDirect) {
            case false?: return .channel
            case true?: break
            case nil: undetermined = true
            }
        }
        return undetermined ? .undetermined : .directMessage
    }

    /// Whether the user's conversation list, or an answer had before, shows
    /// a channel of the file. Asks about no id.
    func isInKnownChannel(_ file: SlackListedFile) async throws -> Bool {
        try await readConversations()
        return namesKnownChannel(file)
    }

    private func namesKnownChannel(_ file: SlackListedFile) -> Bool {
        file.conversationIDs.contains { kinds?[$0].map(Self.isDirect) == false }
    }

    /// `ids` with public channels first, then private ones, then direct
    /// messages, then those Slack says nothing about, each by id. Not
    /// knowing is no error here: it only decides which directory is used.
    func ordered(_ ids: [String]) async throws -> [String] {
        guard ids.count > 1 else { return ids }
        do {
            try await readConversations()
        } catch SlackError.slackError {
            kinds = [:]
        }
        var ranked: [(rank: Int, id: String)] = []
        for id in ids {
            let rank = switch try await kind(of: id) {
            case .publicChannel?: 0
            case .privateChannel?: 1
            case .mpim?, .im?: 2
            case nil: 3
            }
            ranked.append((rank, id))
        }
        return ranked.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }.map(\.id)
    }

    private static func isDirect(_ kind: SlackConversation.Kind) -> Bool { kind == .im || kind == .mpim }

    /// The user's own conversations, asked for once. The list lacks
    /// archived ones and may be cut short, so an id missing from it says
    /// nothing. An error ends the call.
    private func readConversations() async throws {
        guard kinds == nil else { return }
        let listed = try await client.userConversations(credential: credential).conversations
        kinds = Dictionary(listed.filter { $0.isDirect != nil }.map { ($0.id, $0.kind) }) { Self.isDirect($0) ? $0 : $1 }
    }

    /// Asks about an id not known yet, once. Nil when Slack answers with an
    /// error or does not say what it is, and past `maxQuestions`; any other
    /// error ends the call.
    private func kind(of id: String) async throws -> SlackConversation.Kind? {
        if let known = kinds?[id] { return known }
        guard !asked.contains(id), asked.count < Self.maxQuestions, ToolArguments.isSlackID(id) else { return nil }
        asked.insert(id)
        do {
            let answer = try await client.conversationInfo(id: id, credential: credential)
            guard answer.id == id, answer.isDirect != nil else { return nil }
            kinds?[id] = answer.kind
            return answer.kind
        } catch SlackError.slackError {
            return nil
        }
    }
}

/// The files left out because it cannot be told whether they are only in
/// direct messages, or whether they are in the conversation asked for, for the answers of `list_files` and `save_files`.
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

    func note(for filter: FileFilter) -> String? {
        guard count > 0 else { return nil }
        guard filter.conversationID == nil else {
            return "Slack does not say that the files in undetermined_file_ids are in this conversation (it names none or "
                + "only others), so they were left out; to have them, give their ids to save_files as file_ids."
        }
        return "Slack does not say whether the files in undetermined_file_ids are shared only in direct messages, so they "
            + "were left out; to have them, set include_direct_messages, or give their ids to save_files as file_ids."
    }
}
