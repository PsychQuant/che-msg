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
        guard filter.needsPlace else { return files }
        var found: [SlackListedFile] = []
        for file in files {
            if let asked = filter.conversationID {
                if file.conversationIDs.contains(asked) {
                    found.append(file)
                } else if file.isGone {
                    found.append(file.withoutFacts)
                } else {
                    undetermined.add(file)
                }
                continue
            }
            // Nothing of it can be saved, so its place decides only what is
            // said of it, and is not worth a question.
            if file.isGone {
                found.append(try await places.isInKnownChannel(file) ? file : file.withoutFacts)
                continue
            }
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

extension SlackListedFile {
    /// Deleted, or hidden by the plan's limit: Slack often sends these
    /// without their conversations.
    var isGone: Bool { kind == .deleted || kind == .hidden }

    /// Only the id, the mode and what makes the kind: the file may be one of
    /// a direct message.
    var withoutFacts: SlackListedFile { SlackListedFile(id: id, mode: mode, isHiddenByLimit: isHiddenByLimit) }
}
