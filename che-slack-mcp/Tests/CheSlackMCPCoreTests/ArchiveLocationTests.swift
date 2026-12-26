import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Slack archive tool parameters": an
/// `output_dir` inside `.claude` is refused, one inside a git work tree gets
/// a warning.
@Suite("archive_conversation_to_markdown output location")
struct ArchiveLocationTests {
    static func archive(_ transport: MethodTransport, to path: String) async throws -> CallTool.Result {
        let (handler, _) = try await readHandler(transport)
        return await handler.callTool(name: ArchiveToolTests.tool, arguments: [
            "conversation_id": .string("C01"), "output_dir": .string(path), "utc_offset": .string("+08:00"),
        ])
    }

    static func make(_ relative: String, in root: TemporaryDirectory) throws {
        try FileManager.default.createDirectory(at: root.url.appendingPathComponent(relative),
                                                withIntermediateDirectories: true)
    }

    static func link(_ relative: String, to target: String, in root: TemporaryDirectory) throws {
        try FileManager.default.createSymbolicLink(at: root.url.appendingPathComponent(relative),
                                                   withDestinationURL: root.url.appendingPathComponent(target))
    }

    /// The `warning` of a result that is not an error.
    static func warning(_ result: CallTool.Result) throws -> String? {
        try #require(result.isError == false, "\(text(result))")
        return try #require(try json(result) as? [String: Any])["warning"] as? String
    }

    // spectra-scenario: slack-chat-archive / Output directory inside a .claude directory / which output directories are refused
    @Test("spec: a .claude component anywhere, in any letter case or behind a link, refuses the call; similar names do not",
          arguments: [("project/.claude", true), ("project/.claude/rules/slack", true), ("project/.Claude/slack", true),
                      ("link/slack", true), ("project/.claude-archive/slack", false), ("project/claude/slack", false)])
    func claudeDirectory(relative: String, refused: Bool) async throws {
        let root = TemporaryDirectory()
        defer { root.remove() }
        try Self.make("project", in: root)
        if relative.hasPrefix("link") {
            try Self.make("project/.claude/rules", in: root)
            try Self.link("link", to: "project/.claude/rules", in: root)
        }
        let before = root.listing()
        let transport = ArchiveSafetyTests.slack()

        let result = try await Self.archive(transport, to: root.path + "/" + relative)

        guard refused else {
            #expect(result.isError == false, "\(text(result))")
            #expect(root.listing().contains(relative + "/T01/C01/2026-11-01.md"))
            return
        }
        expectError(result, containing: ["output_dir", root.path + "/" + relative, ".claude"])
        #expect(transport.calls.isEmpty)
        #expect(root.listing() == before)
    }

    /// A name that starts with a combining mark forms one Swift `Character`
    /// with the "/" before it; the file system still sees two components.
    @Test("a .claude component before a name that starts with a combining mark refuses the call")
    func claudeDirectoryBeforeCombiningMark() async throws {
        let root = TemporaryDirectory()
        defer { root.remove() }
        try Self.make("project/.claude", in: root)
        let before = root.listing()
        let transport = ArchiveSafetyTests.slack()

        let result = try await Self.archive(transport, to: root.path + "/project/.claude/\u{0301}rules")

        expectError(result, containing: ["output_dir", ".claude"])
        #expect(transport.calls.isEmpty)
        #expect(root.listing() == before)
    }

    /// The path as given is what is refused, also where `..` leaves the
    /// directory again.
    @Test("a .claude component that .. leads out of again refuses the call")
    func claudeDirectoryLeftAgain() async throws {
        let root = TemporaryDirectory()
        defer { root.remove() }
        try Self.make("project/.claude", in: root)
        let before = root.listing()
        let transport = ArchiveSafetyTests.slack()

        let result = try await Self.archive(transport, to: root.path + "/project/.claude/../notes")

        expectError(result, containing: ["output_dir", "project/.claude/../notes", ".claude"])
        #expect(transport.calls.isEmpty)
        #expect(root.listing() == before)
    }

    // spectra-scenario: slack-chat-archive / Output directory inside a git work tree / which archives get a warning
    @Test("spec: an archive inside a git work tree is written, with a warning naming the work tree",
          arguments: [("directory", "project/notes/slack"), ("file", "project/notes/slack"),
                      ("directory", "link/slack"), ("none", "project/notes/slack")])
    func gitWorkTree(git: String, relative: String) async throws {
        let root = TemporaryDirectory()
        defer { root.remove() }
        try Self.make("project/notes", in: root)
        try Self.link("link", to: "project/notes", in: root)
        switch git {
        case "directory": try Self.make("project/.git", in: root)
        case "file":
            try "gitdir: elsewhere\n".write(to: root.url.appendingPathComponent("project/.git"),
                                            atomically: false, encoding: .utf8)
        default: break
        }

        let result = try await Self.archive(ArchiveSafetyTests.slack(), to: root.path + "/" + relative)

        let warning = try Self.warning(result)
        #expect(root.listing().contains("project/notes/slack/T01/C01/2026-11-01.md"))
        if git == "none" {
            #expect(warning == nil)
        } else {
            #expect(warning?.contains("git") == true && warning?.contains("ignores") == true, "\(warning ?? "none")")
            // The path is the resolved one: /private/var on macOS.
            #expect(warning?.contains(root.url.lastPathComponent + "/project;") == true, "\(warning ?? "none")")
        }
    }

    @Test("a call Slack rate limits, which wrote nothing, has the warning too")
    func stoppedEarly() async throws {
        let root = TemporaryDirectory()
        defer { root.remove() }
        try Self.make(".git", in: root)
        let transport = MethodTransport { _ in .response(status: 429, headers: ["Retry-After": "301"], body: "") }

        let result = try await Self.archive(transport, to: root.path + "/slack")

        #expect(text(result).contains(#""stopped_reason":"rate_limited""#), "\(text(result))")
        #expect(try Self.warning(result) != nil)
    }

    /// The team or conversation directory may be a repository of its own.
    @Test("a repository made below output_dir, around the day files, is named")
    func repositoryBelowOutputDir() async throws {
        let root = TemporaryDirectory()
        defer { root.remove() }
        try Self.make("slack/T01/.git", in: root)

        let result = try await Self.archive(ArchiveSafetyTests.slack(), to: root.path + "/slack")

        #expect(try Self.warning(result)?.contains("/slack/T01;") == true)
    }

    @Test("the tool's description and output_dir say what is refused and what is warned about")
    func described() throws {
        let tool = try #require(SlackToolHandler.tools.first { $0.name == ArchiveToolTests.tool })
        let outputDir = tool.inputSchema.objectValue?["properties"]?.objectValue?["output_dir"]?.objectValue
        #expect(outputDir?["description"]?.stringValue?.contains(".claude") == true)
        #expect(tool.description?.contains("git work tree") == true)
    }
}
