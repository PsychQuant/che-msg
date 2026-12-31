import Foundation

/// `<output_dir>/<team_id>/<conversation_id>/files/`, beside the day files
/// and apart from them (spec: slack-files, "Where files are saved"). The
/// archive's rules hold for the directories above; the same holds here: no
/// link is written through, directories are 0700 and files 0600.
struct SavedFilesDirectory {
    static let name = "files"

    let archive: ArchiveDirectory
    var url: URL { archive.conversationDir.appendingPathComponent(Self.name, isDirectory: true) }

    /// The path of `file` relative to `output_dir`.
    func relativePath(_ file: String) -> String { "\(archive.teamID)/\(archive.conversationID)/\(Self.name)/\(file)" }

    /// What is there under a file id.
    struct Saved {
        let name: String
        let size: Int
        let modified: Date
        /// False for a link or a directory, which is neither read nor
        /// replaced.
        let isRegular: Bool
    }

    /// Refuses a link on the way to the directory, or in its place. Asked
    /// again before each file is begun and before it is put in place; an
    /// exchange in the instant between this and the next step is not
    /// noticed.
    func checkOwn() throws(ToolFailure) {
        for directory in [archive.teamDir, archive.conversationDir, url] { try ArchiveDirectory.checkOwnDirectory(directory) }
    }

    /// The files whose names end in a file id, by that id; empty when the
    /// directory does not exist. Refuses a link on the way to it.
    func saved() throws(ToolFailure) -> [String: Saved] {
        try checkOwn()
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            throw ToolFailure("Could not list \(url.path).")
        }
        var saved: [String: Saved] = [:]
        for name in names.sorted() {
            var info = stat()
            guard let id = SavedFileName.id(in: name), saved[id] == nil,
                  lstat(url.appendingPathComponent(name).path, &info) == 0 else { continue }
            saved[id] = Saved(name: name, size: Int(info.st_size),
                              modified: Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)),
                              isRegular: info.st_mode & S_IFMT == S_IFREG)
        }
        return saved
    }

    /// Creates the directory, inside `ArchiveLock.holding`. True when it was
    /// missing.
    func create() throws(ToolFailure) -> Bool {
        let created = try ArchiveDirectory.makeDirectory(url)
        try ArchiveDirectory.checkOwnDirectory(url)
        return created
    }

    /// Removes the directory if nothing was saved in it.
    func removeIfEmpty() { rmdir(url.path) }

    private static let partialPrefix = ".save-"
    private static let partialSuffix = ".tmp"

    /// Removes what a killed run left. With the lock held no other run is
    /// writing here.
    func removeLeftovers() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        where name.hasPrefix(Self.partialPrefix) && name.hasSuffix(Self.partialSuffix) {
            unlink(url.appendingPathComponent(name).path)
        }
    }

    func partialFile() throws(ToolFailure) -> PartialFile {
        try checkOwn()
        return try PartialFile(url.appendingPathComponent(Self.partialPrefix + UUID().uuidString + Self.partialSuffix))
    }

    /// Records that the file was compared with Slack's just now.
    func touch(_ name: String) { utimes(url.appendingPathComponent(name).path, nil) }
}

/// A file being downloaded: a new 0600 file with a name of its own, which
/// `move` puts in place and `discard` removes. `discard` after `move` does
/// nothing.
final class PartialFile {
    private let url: URL
    private var descriptor: Int32
    private var isThere = true
    private(set) var size = 0

    init(_ url: URL) throws(ToolFailure) {
        self.url = url
        descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw ToolFailure("Could not write in \(url.deletingLastPathComponent().path): \(String(cString: strerror(errno))).")
        }
    }

    func write(_ data: Data) throws(ToolFailure) {
        guard ArchiveDirectory.writeAll(descriptor, data) else { throw failure(errno) }
        size += data.count
    }

    /// Whether `file` holds the same bytes.
    func equals(_ file: URL) -> Bool { FileManager.default.contentsEqual(atPath: url.path, andPath: file.path) }

    /// Marks `file` as one received in a message, as the Telegram archive
    /// does, so that macOS checks an app or a script in it before opening.
    static func markQuarantined(_ file: URL) throws {
        var values = URLResourceValues()
        values.quarantineProperties = ["LSQuarantineType": "LSQuarantineTypeInstantMessageAttachment"]
        var file = file
        try file.setResourceValues(values)
    }

    /// Marks the file, then puts it under `target`, replacing what is
    /// there, in one step. A file that cannot be marked is not put there.
    func move(to target: URL, _ markQuarantined: (URL) throws -> Void) throws(ToolFailure) {
        do {
            try markQuarantined(url)
        } catch {
            throw ToolFailure("It could not be marked with the macOS quarantine attribute, so it was not saved.")
        }
        let closed = close(descriptor)
        descriptor = -1
        guard closed == 0, rename(url.path, target.path) == 0 else { throw failure(errno) }
        isThere = false
    }

    func discard() {
        if isThere { unlink(currentPath) }
        if descriptor >= 0 { close(descriptor) }
        descriptor = -1
        isThere = false
    }

    /// Where the file is, also when its directory was moved meanwhile.
    private var currentPath: String {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard descriptor >= 0, fcntl(descriptor, F_GETPATH, &path) == 0 else { return url.path }
        return path.withUnsafeBufferPointer { $0.baseAddress.map { String(cString: $0) } } ?? url.path
    }

    private func failure(_ code: Int32) -> ToolFailure {
        ToolFailure("Could not write the file in \(url.deletingLastPathComponent().path): \(String(cString: strerror(code))).")
    }
}
