import Foundation

/// Where an archive ends up on disk, and what that place would do with
/// other people's messages (spec: slack-chat-archive, "Slack archive tool
/// parameters").
extension ArchiveDirectory {
    /// The one directory name `output_dir` may not go through. Claude Code
    /// loads every `.md` file under `.claude/rules/` as instructions, so a
    /// day file there would turn message text into instructions for later
    /// sessions. A closed list: no other name is added because it seems
    /// similar.
    private static let refusedComponent = ".claude"

    /// Refuses an `output_dir` that leads into `.claude` through a link.
    /// With `checkGiven`, which looks at the path as given, neither a link
    /// into `.claude` nor a `.claude` that is itself a link gets past. A
    /// directory moved or linked into `.claude` later cannot be seen from
    /// here.
    func checkOutsideClaudeDirectory() throws(ToolFailure) {
        let resolved = resolvedOutputDir.path
        guard Self.isInsideClaudeDirectory(resolved) else { return }
        throw Self.claudeRefusal(outputDir.path, "leads into a .claude directory (\(resolved))")
    }

    /// Refuses an `output_dir` with a `.claude` component as given, before
    /// `..` is resolved.
    static func checkGiven(_ path: String) throws(ToolFailure) {
        guard isInsideClaudeDirectory(path) else { return }
        throw claudeRefusal(path, "goes through a .claude directory")
    }

    private static func claudeRefusal(_ path: String, _ leadsTo: String) -> ToolFailure {
        ToolFailure("output_dir \(path) \(leadsTo). Claude Code loads the .md files under .claude/rules "
                    + "as instructions, and an archive holds text other people wrote; choose a directory outside "
                    + ".claude.")
    }

    /// Splits at the bytes the file system splits at. Split by `Character`,
    /// a "/" before a combining mark is not a separator, and `.claude` in
    /// front of it goes unseen.
    private static func isInsideClaudeDirectory(_ path: String) -> Bool {
        path.utf8.split(separator: UInt8(ascii: "/")).contains {
            String(decoding: $0, as: UTF8.self).lowercased() == refusedComponent
        }
    }

    /// The warning for an archive inside a git work tree, nil when it is in
    /// none: its day files could be committed by accident. Only `.git` is
    /// looked for; whether an ignore rule covers the files is left to the
    /// caller, and no `git` process is started.
    var gitWorkTreeWarning: String? {
        gitWorkTreeWarning("The archive is inside", "its day files hold other people's messages verbatim")
    }

    /// The same warning for files saved by `save_files`.
    var savedFilesWarning: String? {
        gitWorkTreeWarning("The saved files are inside", "they are other people's files")
    }

    private func gitWorkTreeWarning(_ start: String, _ content: String) -> String? {
        guard let tree = gitWorkTree else { return nil }
        return "\(start) the git work tree \(tree.path); \(content). Make sure that git ignores them "
            + "there, so that they are not committed or pushed by accident."
    }

    /// The nearest directory, from the conversation directory up, holding a
    /// `.git`: a directory, or a file in a linked work tree or a submodule.
    private var gitWorkTree: URL? {
        var current = resolvedOutputDir.appendingPathComponent(teamID, isDirectory: true)
            .appendingPathComponent(conversationID, isDirectory: true)
        while true {
            var info = stat()
            if stat(current.appendingPathComponent(".git", isDirectory: false).path, &info) == 0,
               [S_IFDIR, S_IFREG].contains(info.st_mode & S_IFMT) { return current }
            if current.path == "/" { return nil }
            current = current.deletingLastPathComponent()
        }
    }

    /// `output_dir` with the symbolic links of its existing part resolved;
    /// the part not yet created is kept as given.
    private var resolvedOutputDir: URL {
        var missing: [String] = []
        var current = outputDir
        while true {
            if let real = realpath(current.path, nil) {
                defer { free(real) }
                return missing.reversed().reduce(URL(fileURLWithPath: String(cString: real), isDirectory: true)) {
                    $0.appendingPathComponent($1, isDirectory: true)
                }
            }
            if current.path == "/" { return outputDir }
            missing.append(current.lastPathComponent)
            current = current.deletingLastPathComponent()
        }
    }
}
