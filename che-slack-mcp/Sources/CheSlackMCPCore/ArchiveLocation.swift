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

    /// Refuses an `output_dir` that is, is inside or leads into `.claude`:
    /// the path as given and the path it resolves to are both looked at, so
    /// neither a link into `.claude` nor a `.claude` that is itself a link
    /// gets past. A directory moved or linked into `.claude` later cannot be
    /// seen from here.
    func checkOutsideClaudeDirectory() throws(ToolFailure) {
        let resolved = resolvedOutputDir
        let leadsTo: String
        if Self.isInsideClaudeDirectory(outputDir) {
            leadsTo = "is inside a .claude directory"
        } else if Self.isInsideClaudeDirectory(resolved) {
            leadsTo = "leads into a .claude directory (\(resolved.path))"
        } else {
            return
        }
        throw ToolFailure("output_dir \(outputDir.path) \(leadsTo). Claude Code loads the .md files under .claude/rules "
                          + "as instructions, and an archive holds text other people wrote; choose a directory outside "
                          + ".claude.")
    }

    private static func isInsideClaudeDirectory(_ url: URL) -> Bool {
        url.pathComponents.contains { $0.lowercased() == refusedComponent }
    }

    /// The warning for an archive inside a git work tree, nil when it is in
    /// none: its day files could be committed by accident. Only `.git` is
    /// looked for; whether an ignore rule covers the files is left to the
    /// caller, and no `git` process is started.
    var gitWorkTreeWarning: String? {
        guard let tree = gitWorkTree else { return nil }
        return "The archive is inside the git work tree \(tree.path); its day files hold other people's messages "
            + "verbatim. Make sure that git ignores them there, so that they are not committed or pushed by accident."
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
