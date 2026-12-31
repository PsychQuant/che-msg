import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Where files are saved": the archive tool's rules.
@Suite("save_files output location", .timeLimit(.minutes(1)))
struct SaveFilesLocationTests {
    static func transport() -> FilesTransport {
        FilesTransport([FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.uploaded("F2", channels: ["C02"])],
                       ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("abc")])
    }

    @Test("an output_dir that leads into .claude, or a team directory that is a link, is refused before Slack is asked",
          arguments: [".claude/rules", "elsewhere"])
    func refusedBefore(target: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make(target, in: output)
        let link = target == "elsewhere" ? "T01" : "link"
        try ArchiveLocationTests.link(link, to: target, in: output)
        let transport = Self.transport()

        let path = target == "elsewhere" ? output.path : output.path + "/link"
        let result = try await SaveFiles.result(transport, output, ["all": .bool(true), "output_dir": .string(path)])

        expectError(result, containing: [target == "elsewhere" ? "symbolic link" : ".claude"])
        #expect(transport.methods.isEmpty)
        #expect(SaveFiles.saved(output).isEmpty)
    }

    // spectra-scenario: slack-files / Links below output_dir / what is not written through
    @Test("spec: a conversation or files directory that is a link, or something else under the file's name, fails its files only",
          arguments: ["T01/C01", "T01/C01/files", "T01/C01/files/a-F1.png"])
    func links(link: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make("elsewhere", in: output)
        try ArchiveLocationTests.make((link as NSString).deletingLastPathComponent, in: output)
        try ArchiveLocationTests.link(link, to: "elsewhere", in: output)

        let answer = try await SaveFiles.run(Self.transport(), output)

        #expect(answer.status("F1") == "failed", "\(answer.raw)")
        #expect(answer.status("F2") == "saved")
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.url.appendingPathComponent("elsewhere").path).isEmpty)
    }

    @Test("a link in another conversation's directory is passed over, not followed")
    func linkElsewhere() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make("elsewhere/files", in: output)
        try Data("abc".utf8).write(to: output.url.appendingPathComponent("elsewhere/files/a-F1.png"))
        try ArchiveLocationTests.make("T01", in: output)
        try ArchiveLocationTests.link("T01/C05", to: "elsewhere", in: output)

        #expect(try await SaveFiles.run(Self.transport(), output).path("F1") == "T01/C01/files/a-F1.png")
    }

    @Test("a copy behind a link does not count as saved", arguments: ["T01/C01", "T01/C01/files"])
    func copyBehindLink(link: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let copy = link == "T01/C01" ? "elsewhere/files" : "elsewhere"
        try ArchiveLocationTests.make(copy, in: output)
        try Data("abc".utf8).write(to: output.url.appendingPathComponent("\(copy)/a-F1.png"))
        try ArchiveLocationTests.make((link as NSString).deletingLastPathComponent, in: output)
        try ArchiveLocationTests.link(link, to: "elsewhere", in: output)

        #expect(try await SaveFiles.run(Self.transport(), output).status("F1") == "failed")
    }

    @Test("inside a git work tree the result has a warning, elsewhere none")
    func gitWarning() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        #expect(try await SaveFiles.run(Self.transport(), output).warning == nil)
        try ArchiveLocationTests.make(".git", in: output)
        let warning = try #require(try await SaveFiles.run(Self.transport(), output).warning)
        #expect(warning.contains("git"))
        #expect(warning.contains("files"))
    }

    @Test("a conversation another call is writing to fails its files only")
    func locked() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make("T01/C01", in: output)
        let lock = try ArchiveLockProbe.hold(output.url.appendingPathComponent("T01/C01"))
        defer { ArchiveLockProbe.release(lock) }

        let answer = try await SaveFiles.run(Self.transport(), output)

        #expect(answer.status("F1") == "failed")
        #expect(answer.reason("F1").contains("running"))
        #expect(answer.status("F2") == "saved")
        #expect(!ArchiveLockProbe.isLocked(output.url.appendingPathComponent("T01/C02")))
    }

    @Test("what a killed run left is removed; other people's files and day files are not touched")
    func leftovers() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make("T01/C01/files", in: output)
        for name in ["T01/C01/files/.save-1234.tmp", "T01/C01/files/mine.txt", "T01/C01/2026-11-01.md"] {
            try Data("x".utf8).write(to: output.url.appendingPathComponent(name))
        }
        _ = try await SaveFiles.run(Self.transport(), output)
        #expect(SaveFiles.saved(output) == ["T01/C01/2026-11-01.md", "T01/C01/files/a-F1.png", "T01/C01/files/mine.txt",
                                            "T01/C02/files/a-F2.png"])
    }
}
