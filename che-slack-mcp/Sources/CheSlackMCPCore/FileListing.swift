import Foundation
import SlackWebLib

/// Reads `files.list` page by page and leaves out what the filter does not
/// want (spec: slack-files, "Direct messages in a file list").
struct FileListing {
    /// Slack's own default; its documentation gives no maximum.
    static let pageSize = 100
    /// `files.info` requests of one listing.
    static let maxDetails = 100

    let client: SlackWebClient
    let credential: SlackCredential
    let filter: FileFilter

    private(set) var walk: SlackFileWalk
    private(set) var directMessageFilesLeftOut = 0
    private(set) var pagesRead = 0
    private(set) var undetermined = UndeterminedFiles()
    private var details = 0
    private let places: FilePlaces

    init(client: SlackWebClient, credential: SlackCredential, filter: FileFilter, from page: Int = 1,
         places: FilePlaces? = nil) {
        self.client = client
        self.credential = credential
        self.filter = filter
        walk = SlackFileWalk(from: page)
        self.places = places ?? FilePlaces(client: client, credential: credential)
    }

    /// The next page's files that are wanted; nil at the end of the list.
    mutating func next() async throws -> [SlackListedFile]? {
        guard let page = walk.nextPage else { return nil }
        let answer = try await client.filesList(channel: filter.conversationID, page: page, count: Self.pageSize,
                                                credential: credential)
        pagesRead += 1
        var files: [SlackListedFile] = []
        for file in walk.take(answer) { files.append(try await detailed(file)) }
        if let asked = filter.conversationID {
            // What Slack returns beside the conversation asked for is not used.
            for file in files where file.conversationIDs.isEmpty { undetermined.add(file) }
            return files.filter { $0.conversationIDs.contains(asked) }
        }
        guard filter.leavesDirectMessagesOut else { return files }
        var found: [SlackListedFile] = []
        for file in files {
            switch try await places.place(of: file) {
            case .channel: found.append(file)
            case .directMessage: directMessageFilesLeftOut += 1
            case .undetermined: undetermined.add(file)
            }
        }
        return found
    }

    /// A file of the mode `file_access` (shared through Slack Connect) comes
    /// without its facts; Slack documents asking `files.info` for them. It
    /// stays as it is when Slack answers with an error.
    private mutating func detailed(_ file: SlackListedFile) async throws -> SlackListedFile {
        guard file.mode == "file_access", details < Self.maxDetails, ToolArguments.isSlackID(file.id) else { return file }
        details += 1
        do {
            let answer = try await client.fileInfo(id: file.id, credential: credential)
            return answer.id == file.id ? answer : file
        } catch SlackError.slackError {
            return file
        }
    }
}
