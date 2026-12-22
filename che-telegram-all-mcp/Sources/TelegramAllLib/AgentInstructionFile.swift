import Foundation

/// File names AI agents load as instructions wherever the file lies (PsychQuant/che-msg#151): from the
/// project's top directory at the start, and from any other directory when they read files in it. A dump is
/// not written to one, and downloaded media is not saved under one.
enum AgentInstructionFile {
    /// A closed list: no other name is added because it seems similar.
    static let names = ["CLAUDE.md", "CLAUDE.local.md", "AGENTS.md", "GEMINI.md"]

    /// Whether `name` is one of `names`, compared without regard to letter case. Case is folded, not
    /// lowercased, because the file system folds it: `AGENT` + U+017F (long s) + `.md` opens `AGENTS.md`.
    static func isName(_ name: String) -> Bool {
        names.contains { ScalarPath.same(folded($0), folded(name)) }
    }

    /// Whether the final component of `path` is one, as given or, for a link to such a file, with the links
    /// of its existing part resolved. A relative path is read from the current directory.
    static func isNamed(by path: String) -> ArchiveLocation.Inside? {
        if finalComponentIsName(path) { return .asGiven }
        if let resolved = resolvedOnLongestExistingPrefix(ScalarPath.absolute(path)), finalComponentIsName(resolved) {
            return .throughLink
        }
        return nil
    }

    /// The name to save a file someone else named under: an underscore in front of an instruction file's
    /// name, so that agents do not load it and the original name stays readable.
    static func harmless(_ name: String) -> String {
        isName(name) ? "_" + name : name
    }

    private static func finalComponentIsName(_ path: String) -> Bool {
        ScalarPath.components(of: path).last.map(isName) ?? false
    }

    private static func folded(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil)
    }
}
