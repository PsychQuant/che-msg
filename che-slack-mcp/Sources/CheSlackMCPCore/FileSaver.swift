import Foundation
import SlackWebLib

/// One `save_files` call: finds the files, decides which are to be fetched,
/// then fetches them one after another, a directory at a time under its
/// lock (spec: slack-files).
final class FileSaver {
    enum Selection {
        case chosen([String])
        case all(FileFilter)
    }

    struct Request {
        let selection: Selection
        let outputDir: URL
        let maxFileBytes: Int
    }

    /// A file to fetch, and what is saved under its id.
    struct Item {
        let file: SlackListedFile
        let address: String
        let directory: SavedFilesDirectory
        var saved: SavedFilesDirectory.Saved?
    }

    let client: SlackWebClient
    let credential: SlackCredential
    let teamID: String
    let request: Request
    private let limits: FileSaveLimits
    private let now: @Sendable () -> Date
    private let markQuarantined: @Sendable (URL) throws -> Void

    var progress = FileSaveProgress()
    var requests = 0
    private var bytes = 0
    private var started = Date()
    /// What each directory holds, read once while the files are sorted.
    private var contents: [String: [String: SavedFilesDirectory.Saved]] = [:]

    init(client: SlackWebClient, credential: SlackCredential, teamID: String, request: Request,
         limits: FileSaveLimits, now: @escaping @Sendable () -> Date,
         markQuarantined: @escaping @Sendable (URL) throws -> Void) {
        self.client = client
        self.credential = credential
        self.teamID = teamID
        self.request = request
        self.limits = limits
        self.now = now
        self.markQuarantined = markQuarantined
    }

    func run() async throws {
        let items = try await wantedFiles().compactMap(item)
        started = now()
        // New files first: canvases saved before are fetched again on every
        // call, the one checked longest ago first, so each call gets further.
        let new = items.filter { $0.saved == nil || $0.file.kind == .uploaded }
        let again = items.filter { $0.saved != nil && $0.file.kind != .uploaded }
            .sorted { ($0.saved?.modified ?? .distantPast) < ($1.saved?.modified ?? .distantPast) }
        for group in Self.byDirectory(new) + Self.byDirectory(again) { try await save(group) }
    }

    /// Groups in the order of their first item.
    private static func byDirectory(_ items: [Item]) -> [[Item]] {
        var order: [String] = []
        let groups = Dictionary(grouping: items) { $0.directory.url.path }
        for item in items where !order.contains(item.directory.url.path) { order.append(item.directory.url.path) }
        return order.compactMap { groups[$0] }
    }

    // MARK: - Which files

    private func wantedFiles() async throws -> [SlackListedFile] {
        var files: [SlackListedFile] = []
        switch request.selection {
        case let .chosen(ids):
            for id in ids {
                do {
                    files.append(try await client.fileInfo(id: id, credential: credential))
                } catch let SlackError.slackError(code) {
                    progress.entries.append(.init(id: id, status: .failed, reason: "Slack answered \(code)."))
                }
            }
        case let .all(filter):
            var listing = FileListing(client: client, credential: credential, filter: filter)
            while listing.pagesRead < limits.listPages, let found = try await listing.next() { files += found }
            progress.listingComplete = listing.walk.nextPage == nil
            if filter.leavesDirectMessagesOut {
                progress.directMessageFilesLeftOut = listing.directMessageFilesLeftOut
                progress.undetermined = listing.undetermined
            }
        }
        return files
    }

    /// The file to fetch, or nil after recording why it is not fetched.
    private func item(_ file: SlackListedFile) -> Item? {
        do throws(ToolFailure) {
            guard ToolArguments.isSlackID(file.id) else { throw ToolFailure("Its id is not letters and digits.") }
            switch file.kind {
            case .uploaded, .canvas: break
            case .external: return done(file, .link, url: file.shownAddress)
            case .deleted: return done(file, .unavailable, reason: "It was deleted in Slack.")
            case .hidden: return done(file, .unavailable, reason: "It is too old for the workspace's plan.")
            case .other:
                return done(file, .unavailable, reason: "Slack does not say that it is an uploaded file or a canvas; "
                            + "when it was found with all, try its id in file_ids.")
            }
            let (directory, saved) = try place(of: file)
            if let saved {
                guard saved.isRegular else {
                    throw ToolFailure("\(directory.relativePath(saved.name)) is not a regular file; move it aside.")
                }
                if file.kind == .uploaded, file.size == nil || file.size == saved.size {
                    return done(file, .skipped, path: directory.relativePath(saved.name))
                }
            }
            if file.kind == .uploaded, let size = file.size, size > request.maxFileBytes {
                throw ToolFailure("It has \(size) bytes, more than max_file_bytes (\(request.maxFileBytes)).")
            }
            guard let address = file.urlPrivateDownload ?? file.urlPrivate else {
                throw ToolFailure("Slack gives no address for it.")
            }
            return Item(file: file, address: address, directory: directory, saved: saved)
        } catch {
            return done(file, .failed, reason: error.message)
        }
    }

    @discardableResult
    func done(_ file: SlackListedFile, _ status: FileSaveReport.Status, path: String? = nil, bytes: Int? = nil,
              url: String? = nil, reason: String? = nil, note: String? = nil) -> Item? {
        progress.entries.append(.init(id: file.id, name: file.name ?? file.title, kind: file.kind.rawValue,
                                      status: status, path: path, bytes: bytes, url: url, reason: reason, note: note))
        return nil
    }

    /// Where the file goes: where it is saved already, in any of its
    /// conversations, or else the first of them. Channels come before
    /// private ones and direct messages, each in the order of their ids, so
    /// the answer does not depend on the order Slack uses.
    private func place(of file: SlackListedFile) throws(ToolFailure)
        -> (SavedFilesDirectory, SavedFilesDirectory.Saved?) {
        var ids = (file.channels.sorted() + file.groups.sorted() + file.ims.sorted()).filter(ToolArguments.isSlackID)
        if ids.isEmpty, case let .all(filter) = request.selection, let asked = filter.conversationID { ids = [asked] }
        var directories: [SavedFilesDirectory] = []
        for id in ids {
            directories.append(SavedFilesDirectory(archive: try ArchiveDirectory(outputDir: request.outputDir, teamID: teamID,
                                                                                 conversationID: id)))
        }
        directories.append(SavedFilesDirectory(archive: try ArchiveDirectory(withoutConversationIn: request.outputDir,
                                                                             teamID: teamID)))
        for directory in directories {
            if let saved = try content(of: directory)[file.id] { return (directory, saved) }
        }
        return (directories[0], nil)
    }

    private func content(of directory: SavedFilesDirectory) throws(ToolFailure) -> [String: SavedFilesDirectory.Saved] {
        if let known = contents[directory.url.path] { return known }
        let saved = try directory.saved()
        contents[directory.url.path] = saved
        if !saved.isEmpty { warnOfGit(directory) }
        return saved
    }

    // MARK: - Fetching

    /// Saves the files of one directory with its lock held. When the lock or
    /// the directory cannot be had, only these files fail.
    private func save(_ items: [Item]) async throws {
        guard progress.stopped == nil, let directory = items.first?.directory else {
            progress.left += items.count
            return
        }
        do {
            try await ArchiveLock.holding(directory.archive) {
                let created = try directory.create()
                defer { if created { directory.removeIfEmpty() } }
                directory.removeLeftovers()
                let saved = try directory.saved()   // another call may have saved some meanwhile
                for var item in items {
                    if progress.stopped == nil { progress.stopped = usedUp(next: item.file) }
                    guard progress.stopped == nil else {
                        progress.left += 1
                        continue
                    }
                    item.saved = saved[item.file.id]
                    try await fetch(item)
                }
            }
        } catch let failure as ToolFailure {
            for item in items { done(item.file, .failed, reason: failure.message) }
        }
        warnOfGit(directory)
    }

    private func warnOfGit(_ directory: SavedFilesDirectory) {
        if progress.warning == nil { progress.warning = directory.archive.savedFilesWarning }
    }

    /// The limit that ends the call before `file`; none before the first.
    private func usedUp(next file: SlackListedFile) -> FileSaveReport.StopReason? {
        guard requests > 0 else { return nil }
        if requests >= limits.requests { return .request_budget }
        if now().timeIntervalSince(started) >= Double(limits.seconds) { return .time_budget }
        let expected = file.kind == .uploaded ? file.size ?? 0 : 0
        return bytes + expected > limits.bytes ? .byte_budget : nil
    }

    /// Fetches one file and records what became of it. Throws only what
    /// ends the call: a cancellation or a session Slack no longer accepts.
    private func fetch(_ item: Item) async throws {
        requests += 1
        let download: FileDownload
        do {
            download = try FileDownload(item: item, maxBytes: request.maxFileBytes,
                                        markQuarantined: markQuarantined)
        } catch {
            done(item.file, .failed, reason: error.message)
            return
        }
        defer {
            bytes += download.partial.size
            download.partial.discard()
        }
        do {
            try await download.run(client, credential)
            let result = try download.keep()
            done(item.file, result.isNew ? .saved : .skipped, path: item.directory.relativePath(result.name),
                 bytes: download.partial.size, note: result.note)
        } catch let refused as FileDownload.Refused {
            if refused.checksSession { try await checkSession() }
            done(item.file, .failed, reason: refused.reason)
        } catch let failure as ToolFailure {
            done(item.file, .failed, reason: failure.message)
        } catch let SlackError.rateLimited(seconds) {
            progress.stopped = .rate_limited
            progress.retryAfterSeconds = seconds
            progress.left += 1
        } catch let SlackError.network(description) {
            done(item.file, .failed, reason: "Network error: \(description)")
        }
    }

    /// Asks `auth.test` after an answer that a session no longer valid would
    /// explain, and throws when it is that; any other trouble with the
    /// question leaves the file's own reason.
    private func checkSession() async throws {
        requests += 1
        do {
            _ = try await client.authTest(credential: credential)
        } catch let error as SlackError {
            switch error {
            case .sessionInvalid, .enterpriseRestricted: throw error
            case .rateLimited, .slackError, .network: return
            }
        }
    }
}
