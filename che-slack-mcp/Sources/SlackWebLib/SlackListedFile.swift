import Foundation

/// One file as `files.list` and `files.info` describe it. Only `id` is
/// required; a field that is missing or of another JSON type is nil, so one
/// odd entry does not fail the whole page.
public struct SlackListedFile: Equatable, Sendable, Decodable {
    /// What can be done with the file (spec: slack-web-client, "Kinds of
    /// files"). Slack documents only the modes `hosted`, `external`,
    /// `snippet` and `post`; the others are what it was seen to send.
    public enum Kind: String, Sendable {
        /// Uploaded to Slack, or a snippet: `size` is the length in bytes.
        case uploaded
        /// Written in Slack; downloaded as HTML or plain text, whose length
        /// is not `size`.
        case canvas
        /// Kept elsewhere; Slack holds only its address.
        case external
        case deleted
        /// Too old for the workspace's plan.
        case hidden
        case other
    }

    public let id: String
    public let name: String?
    public let title: String?
    public let mimetype: String?
    public let filetype: String?
    public let mode: String?
    public let size: Int?
    /// Seconds since 1970.
    public let created: Int?
    public let user: String?
    /// Conversation ids: public channels, private ones, direct messages.
    /// Slack does not document which of the three holds a group direct
    /// message.
    public let channels: [String]
    public let groups: [String]
    public let ims: [String]
    public let isExternal: Bool
    public let isHiddenByLimit: Bool
    public let externalURL: String?
    /// Addresses that need the credential, except an external file's
    /// `url_private`, which is its address elsewhere.
    public let urlPrivate: String?
    public let urlPrivateDownload: String?

    public init(id: String, name: String? = nil, title: String? = nil, mimetype: String? = nil,
                filetype: String? = nil, mode: String? = nil, size: Int? = nil, created: Int? = nil,
                user: String? = nil, channels: [String] = [], groups: [String] = [], ims: [String] = [],
                isExternal: Bool = false, isHiddenByLimit: Bool = false, externalURL: String? = nil, urlPrivate: String? = nil,
                urlPrivateDownload: String? = nil) {
        self.id = id
        self.name = name
        self.title = title
        self.mimetype = mimetype
        self.filetype = filetype
        self.mode = mode
        self.size = size
        self.created = created
        self.user = user
        self.channels = channels
        self.groups = groups
        self.ims = ims
        self.isExternal = isExternal
        self.isHiddenByLimit = isHiddenByLimit
        self.externalURL = externalURL
        self.urlPrivate = urlPrivate
        self.urlPrivateDownload = urlPrivateDownload
    }

    enum CodingKeys: String, CodingKey {
        case id, name, title, mimetype, filetype, mode, size, created, user, channels, groups, ims
        case isExternal = "is_external"
        case isHiddenByLimit = "is_hidden_by_limit"
        case externalURL = "external_url"
        case urlPrivate = "url_private"
        case urlPrivateDownload = "url_private_download"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func field<T: Decodable>(_ key: CodingKeys) -> T? { try? container.decode(T.self, forKey: key) }
        let hidden: Int = field(.isHiddenByLimit) ?? 0   // Slack documents an integer
        self.init(id: try container.decode(String.self, forKey: .id), name: field(.name), title: field(.title),
                  mimetype: field(.mimetype), filetype: field(.filetype), mode: field(.mode), size: field(.size),
                  created: field(.created), user: field(.user), channels: field(.channels) ?? [],
                  groups: field(.groups) ?? [], ims: field(.ims) ?? [], isExternal: field(.isExternal) ?? false,
                  isHiddenByLimit: hidden != 0,
                  externalURL: field(.externalURL), urlPrivate: field(.urlPrivate),
                  urlPrivateDownload: field(.urlPrivateDownload))
    }

    public var kind: Kind {
        if mode == "tombstone" { return .deleted }
        if mode == "hidden_by_limit" || isHiddenByLimit { return .hidden }
        if mode == "external" || isExternal { return .external }
        let canvasNames = ["quip", "canvas"]
        if canvasNames.contains(mode ?? "") || canvasNames.contains(filetype ?? "")
            || mimetype == "application/vnd.slack-docs" { return .canvas }
        return mode == "hosted" || mode == "snippet" ? .uploaded : .other
    }
}

/// One `files.list` answer.
public struct SlackFilePage: Equatable, Sendable {
    public let files: [SlackListedFile]
    /// `paging.page` and `paging.pages`, when Slack sent them.
    public let page: Int?
    public let pages: Int?

    public init(files: [SlackListedFile], page: Int? = nil, pages: Int? = nil) {
        self.files = files
        self.page = page
        self.pages = pages
    }
}

/// Where a walk through `files.list` stands (spec: slack-web-client, "The
/// end of a file list"). `paging.total` and `paging.pages` also count files
/// the user cannot see, so they never say that a list is complete; a page
/// with nothing new is passed over while they say that others follow. The
/// caller bounds the number of pages.
public struct SlackFileWalk: Sendable {
    /// The page to ask for next; nil at the end.
    public private(set) var nextPage: Int?
    private var seen: Set<String> = []

    public init(from page: Int) { nextPage = page }

    /// Takes the answer to `nextPage`; returns its files not seen before
    /// (an upload meanwhile moves files to the next page).
    public mutating func take(_ page: SlackFilePage) -> [SlackListedFile] {
        guard let asked = nextPage else { return [] }
        if let answered = page.page, answered != asked {
            nextPage = nil   // past the last page, Slack answered another one
            return []
        }
        let new = page.files.filter { seen.insert($0.id).inserted }
        nextPage = !new.isEmpty || asked < page.pages ?? 0 ? asked + 1 : nil
        return new
    }
}

extension SlackWebClient {
    private struct FilesAnswer: Decodable {
        struct Paging: Decodable {
            let page: Int?
            let pages: Int?
        }

        let files: [SlackListedFile]
        let paging: Paging?
    }

    /// One `files.list` page, of the whole workspace or of `channel`. Files
    /// hidden by the plan's limit come only when asked for; Slack then sends
    /// them with little more than their id.
    public func filesList(channel: String?, page: Int, count: Int,
                          credential: SlackCredential) async throws -> SlackFilePage {
        var parameters = ["page": String(page), "count": String(count),
                          "show_files_hidden_by_limit": "true"]
        parameters["channel"] = channel
        let answer = try Self.decode(FilesAnswer.self,
                                     try await call("files.list", parameters: parameters, credential: credential))
        return SlackFilePage(files: answer.files, page: answer.paging?.page, pages: answer.paging?.pages)
    }

    private struct FileAnswer: Decodable {
        let file: SlackListedFile
    }

    /// `files.info` for `id`.
    public func fileInfo(id: String, credential: SlackCredential) async throws -> SlackListedFile {
        try Self.decode(FileAnswer.self,
                        try await call("files.info", parameters: ["file": id], credential: credential)).file
    }
}
