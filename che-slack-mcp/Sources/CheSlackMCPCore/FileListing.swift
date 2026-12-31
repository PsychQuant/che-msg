import Foundation
import SlackWebLib

/// Reads `files.list` page by page and leaves out what the filter does not
/// want (spec: slack-files, "Direct messages in a file list").
struct FileListing {
    /// Slack's own default; its documentation gives no maximum.
    static let pageSize = 100

    let client: SlackWebClient
    let credential: SlackCredential
    let filter: FileFilter

    private(set) var walk: SlackFileWalk
    private(set) var directMessageFilesLeftOut = 0
    private(set) var pagesRead = 0
    private(set) var undetermined = UndeterminedFiles()
    private var places: FilePlaces

    init(client: SlackWebClient, credential: SlackCredential, filter: FileFilter, from page: Int = 1) {
        self.client = client
        self.credential = credential
        self.filter = filter
        walk = SlackFileWalk(from: page)
        places = FilePlaces(client: client, credential: credential)
    }

    /// The next page's files that are wanted; nil at the end of the list.
    mutating func next() async throws -> [SlackListedFile]? {
        guard let page = walk.nextPage else { return nil }
        let answer = try await client.filesList(channel: filter.conversationID, page: page, count: Self.pageSize,
                                                credential: credential)
        pagesRead += 1
        let files = walk.take(answer)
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
}
