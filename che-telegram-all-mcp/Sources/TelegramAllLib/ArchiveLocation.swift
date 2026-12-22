import Foundation

/// Where an archive ends up on disk, and what that place would do with other people's messages
/// (telegram-chat-archive, "Archive tool parameters"; PsychQuant/che-msg#151). Both checks look at
/// `<output_dir>/<chat_id>`, because a `<chat_id>/` that is a symbolic link is followed (#76).
public enum ArchiveLocation {
    /// The one directory name an archive may not go through. Claude Code loads every `.md` file under
    /// `.claude/rules/` as instructions, so a day file, or a downloaded `.md` file, would turn other
    /// people's text into instructions for later sessions. A closed list: no other name is added
    /// because it seems similar.
    private static let refusedComponent = ".claude"

    /// How a chat directory is inside a `.claude` directory.
    public enum Inside: Equatable, Sendable {
        /// The path itself goes through one.
        case asGiven
        /// A symbolic link in the path leads there.
        case throughLink
    }

    /// Whether `chatDir` is inside a `.claude` directory (in any letter case), as given or with the links
    /// of its existing part resolved. A path that cannot be resolved is judged as given; it cannot be
    /// written to either. A directory moved or linked into `.claude` later cannot be seen from here.
    public static func insideClaudeDirectory(_ chatDir: URL) -> Inside? {
        if goesThroughClaude(chatDir.path) { return .asGiven }
        if let resolved = resolvedOnLongestExistingPrefix(chatDir.path), goesThroughClaude(resolved) { return .throughLink }
        return nil
    }

    private static func goesThroughClaude(_ path: String) -> Bool {
        ScalarPath.components(of: path).contains { ScalarPath.same($0.lowercased(), refusedComponent) }
    }

    /// The warning for a chat directory inside a git work tree, nil when it is in none: its files could be
    /// committed by accident. Only `.git` is looked for; whether an ignore rule covers the files is left to
    /// the caller, and no `git` process is started.
    public static func gitWorkTreeWarning(_ chatDir: URL) -> String? {
        guard let tree = gitWorkTree(holding: chatDir) else { return nil }
        return "The archive is inside the git work tree \(tree); its files hold other people's messages and media "
            + "verbatim. Make sure that git ignores them there, so that they are not committed or pushed by accident."
    }

    /// The nearest directory, from `chatDir` up with links resolved, holding a `.git`: a directory, or a
    /// file in a linked work tree or a submodule.
    private static func gitWorkTree(holding chatDir: URL) -> String? {
        var components = ScalarPath.components(of: resolvedOnLongestExistingPrefix(chatDir.path) ?? chatDir.path)
        while true {
            let directory = "/" + components.joined(separator: "/")
            var info = stat()
            if stat((components.isEmpty ? "" : directory) + "/.git", &info) == 0,
               [S_IFDIR, S_IFREG].contains(info.st_mode & S_IFMT) { return directory }
            if components.popLast() == nil { return nil }
        }
    }
}
