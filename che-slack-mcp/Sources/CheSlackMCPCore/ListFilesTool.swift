import Foundation
import CheMCPKit
import SlackWebLib

/// `list_files` (spec: slack-files, "Listing files").
extension SlackToolHandler {
    /// `page`: Slack has no end of its own that could be checked against.
    static let listFilesPage = IntegerBounds(range: 1...100_000, defaultValue: 1)
    /// Pages one call reads at most: pages whose files are all left out cost
    /// a request each. Our own choice.
    static let listFilesMaxPages = 10

    struct ListedFile: Encodable {
        let id: String
        let name: String?
        let title: String?
        let type: String?
        let mode: String?
        let kind: String
        let size: Int?
        /// UTC, such as 2026-11-01T02:05:00Z.
        let created: String?
        let user_id: String?
        let conversation_ids: [String]
        let url: String?

        init(_ file: SlackListedFile) {
            id = file.id
            name = file.name
            title = file.title
            type = file.filetype
            mode = file.mode
            kind = file.kind.rawValue
            size = file.size
            created = file.created.map { Date(timeIntervalSince1970: TimeInterval($0)).formatted(.iso8601) }
            user_id = file.user
            conversation_ids = file.conversationIDs
            url = file.shownAddress
        }
    }

    private struct FileList: Encodable {
        let _notice = messageNotice
        let conversation_id: String?
        let page: Int
        let files: [ListedFile]
        let direct_message_files_left_out: Int?
        let undetermined_files_left_out: Int?
        let undetermined_file_ids: [String]?
        let has_more: Bool
        let next_page: Int?
        let note: String?
    }

    private struct ListFilesRequest {
        let filter: FileFilter
        let page: Int
    }

    func listFiles(_ arguments: [String: Value]) async -> CallTool.Result {
        await checked(arguments, { args throws(ToolFailure) in
            ListFilesRequest(filter: try FileFilter(args), page: try args.integer("page", Self.listFilesPage))
        }) { request, selection in
            var listing = FileListing(client: client, credential: selection.credential, filter: request.filter,
                                      from: request.page)
            var files: [ListedFile] = []
            while files.count < FileListing.pageSize, listing.pagesRead < Self.listFilesMaxPages,
                  let found = try await listing.next() {
                files += found.map(ListedFile.init)
            }
            let leavesOut = request.filter.leavesDirectMessagesOut
            return ToolResult.json(FileList(
                conversation_id: request.filter.conversationID, page: request.page, files: files,
                direct_message_files_left_out: leavesOut ? listing.directMessageFilesLeftOut : nil,
                undetermined_files_left_out: request.filter.needsPlace ? listing.undetermined.count : nil,
                undetermined_file_ids: listing.undetermined.shownIDs,
                has_more: listing.walk.nextPage != nil, next_page: listing.walk.nextPage,
                note: listing.undetermined.note(for: request.filter)))
        }
    }
}

extension SlackListedFile {
    /// Every conversation Slack names, channels first, each once.
    var conversationIDs: [String] {
        var ids: [String] = []
        for id in channels + groups + ims where !ids.contains(id) { ids.append(id) }
        return ids
    }

    /// An external file's address, nil for every other kind: those lead to
    /// Slack and need the credential. Also nil when the address is Slack's
    /// own, is no web address or holds a user name or password.
    var shownAddress: String? {
        guard kind == .external, let address = externalURL ?? urlPrivate,
              let parts = URLComponents(string: address), ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host?.lowercased(), !host.isEmpty, parts.user == nil, parts.password == nil,
              !["slack.com", "slack-files.com", "slack-edge.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        return address
    }
}
