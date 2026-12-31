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
        var isSavedCanvas: Bool { saved != nil && file.kind == .canvas }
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
    private struct Copy {
        let directory: SavedFilesDirectory
        let saved: SavedFilesDirectory.Saved
    }
    private var knownCopies: [String: Copy]?
    private let places: FilePlaces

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
        places = FilePlaces(client: client, credential: credential)
    }

    func run() async throws {
        var items: [Item] = []
        for file in try await wantedFiles() {
            if let item = try await item(file) { items.append(item) }
        }
        started = now()
        // What is not on disk comes first, then uploads of another size.
        // Canvases on disk are fetched again on every call, the one checked
        // longest ago first, so that each call gets further.
        let missing = items.filter { $0.saved == nil }
        let changed = items.filter { $0.saved != nil && !$0.isSavedCanvas }
        let again = items.filter(\.isSavedCanvas)
            .sorted { ($0.saved?.modified ?? .distantPast) < ($1.saved?.modified ?? .distantPast) }
        for group in [missing, changed, again].flatMap(Self.byDirectory) { try await save(group) }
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
            var listing = FileListing(client: client, credential: credential, filter: filter, places: places)
            while listing.pagesRead < limits.listPages, let found = try await listing.next() { files += found }
            progress.listingComplete = listing.walk.nextPage == nil
            if filter.leavesDirectMessagesOut { progress.directMessageFilesLeftOut = listing.directMessageFilesLeftOut }
            if filter.needsPlace {
                progress.undetermined = listing.undetermined
                progress.undeterminedNote = listing.undetermined.note(for: filter)
            }
        }
        return files
    }

    /// The file to fetch, or nil after recording why it is not fetched.
    private func item(_ file: SlackListedFile) async throws -> Item? {
        do {
            guard ToolArguments.isSlackID(file.id) else { throw ToolFailure("Its id is not capital letters and digits.") }
            switch file.kind {
            case .uploaded, .canvas: break
            case .external: return done(file, .link, url: file.shownAddress)
            case .deleted: return done(file, .unavailable, reason: "It was deleted in Slack.")
            case .hidden: return done(file, .unavailable, reason: "It is too old for the workspace's plan.")
            case .other:
                return done(file, .unavailable, reason: "It is neither an uploaded file nor a canvas, or Slack does not "
                            + "say so; this tool does not save it.")
            }
            let (directory, saved) = try await place(of: file)
            if let saved {
                try Self.checkRegular(saved, in: directory)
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
        } catch let error as ToolFailure {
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

    /// Where the file goes, and its copy: where a copy is saved already,
    /// whatever conversation that is, or else its first conversation in the
    /// order of `FilePlaces`, which is the same on every run.
    private func place(of file: SlackListedFile) async throws -> (SavedFilesDirectory, SavedFilesDirectory.Saved?) {
        let ids = file.conversationIDs.filter(ToolArguments.isSlackID)
        if let copy = try copies()[file.id] {
            warnOfGit(copy.directory)
            return (copy.directory, copy.saved)
        }
        return (try directory(try await places.ordered(ids).first ?? ArchiveDirectory.withoutConversation), nil)
    }

    private func directory(_ conversation: String) throws(ToolFailure) -> SavedFilesDirectory {
        SavedFilesDirectory(archive: conversation == ArchiveDirectory.withoutConversation
            ? try ArchiveDirectory(withoutConversationIn: request.outputDir, teamID: teamID)
            : try ArchiveDirectory(outputDir: request.outputDir, teamID: teamID, conversationID: conversation))
    }

    /// Every copy in the team's directory by file id, read once. A
    /// conversation's directory that is a link, or cannot be read, is passed
    /// over. Of two copies the regular file counts, then the first by path.
    private func copies() throws(ToolFailure) -> [String: Copy] {
        if let known = knownCopies { return known }
        var found: [String: Copy] = [:]
        let team = try directory(ArchiveDirectory.withoutConversation).archive.teamDir
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: team.path)) ?? []).sorted()
        for name in names where name == ArchiveDirectory.withoutConversation || ToolArguments.isSlackID(name) {
            guard let directory = try? directory(name), let saved = try? directory.saved() else { continue }
            for (id, copy) in saved where found[id] == nil || (copy.isRegular && found[id]?.saved.isRegular == false) {
                found[id] = Copy(directory: directory, saved: copy)
            }
        }
        knownCopies = found
        return found
    }

    // MARK: - Fetching

    /// Saves the files of one directory with its lock held. When the lock or
    /// the directory cannot be had, only these files fail.
    private func save(_ items: [Item]) async throws {
        guard progress.stopped == nil, let directory = items.first?.directory else {
            items.forEach(leave)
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
                        leave(item)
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

    private func leave(_ item: Item) {
        progress.left += 1
        if item.isSavedCanvas { progress.savedCanvasesLeft += 1 }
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
            if let saved = item.saved { try Self.checkRegular(saved, in: item.directory) }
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
            guard try await finishesInTime(download) else {
                progress.stopped = .time_budget
                progress.cutOff = item.file.id
                leave(item)
                return
            }
            if download.needsSession, try await !sessionIsValid() {
                throw FileDownload.Refused(reason: "The canvas has a form or a script and Slack did not confirm the "
                                           + "session, so it may be a sign-in page.")
            }
            let result = try download.keep()
            done(item.file, result.isNew ? .saved : .skipped, path: item.directory.relativePath(result.name),
                 bytes: download.partial.size, note: result.note)
        } catch let refused as FileDownload.Refused {
            if refused.checksSession { _ = try await sessionIsValid() }
            done(item.file, .failed, reason: refused.reason)
        } catch let failure as ToolFailure {
            done(item.file, .failed, reason: failure.message)
        } catch let SlackError.rateLimited(seconds) {
            progress.stopped = .rate_limited
            progress.retryAfterSeconds = seconds
            leave(item)
        } catch let SlackError.network(description) {
            done(item.file, .failed, reason: "Network error: \(description)")
        }
    }

    /// Runs the download, and ends it when the call's time is over: then
    /// false. That covers waiting for the workspace's turn and after a 429.
    private func finishesInTime(_ download: FileDownload) async throws -> Bool {
        let seconds = max(0, Double(limits.seconds) - now().timeIntervalSince(started))
        // Used by the task alone until it has ended, which is waited for.
        nonisolated(unsafe) let download = download
        let work = Task { [client, credential] in try await download.run(client, credential) }
        let timer = Task {
            try await Task.sleep(for: .seconds(seconds))
            work.cancel()
        }
        defer { timer.cancel() }
        do {
            try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            return true
        } catch is CancellationError where !Task.isCancelled {
            return false
        }
    }

    private static func checkRegular(_ saved: SavedFilesDirectory.Saved,
                                     in directory: SavedFilesDirectory) throws(ToolFailure) {
        guard saved.isRegular else {
            throw ToolFailure("\(directory.relativePath(saved.name)) is not a regular file; move it aside.")
        }
    }

    /// Asks `auth.test` after an answer that a session no longer valid would
    /// explain, and throws when it is that. False when any other trouble
    /// with the question leaves it open.
    private func sessionIsValid() async throws -> Bool {
        requests += 1
        do {
            _ = try await client.authTest(credential: credential)
            return true
        } catch let error as SlackError {
            switch error {
            case .sessionInvalid, .enterpriseRestricted: throw error
            case .rateLimited, .slackError, .network: return false
            }
        }
    }
}
