import Foundation
import Testing
@testable import InstagramArchiveCore

@Suite struct OutputLocationTests {
    let scratch: ScratchDirectory
    var root: String { scratch.url.path }

    init() throws {
        scratch = try ScratchDirectory()
        for path in ["plain", "repo", "project/.claude/rules", "project/.claude-archive"] { _ = try scratch.directory(path) }
        let git = Process()
        git.executableURL = URL(filePath: "/usr/bin/git")
        git.arguments = ["init", "-q", root + "/repo"]
        try git.run()
        git.waitUntilExit()
        try "ignored/\n".write(toFile: root + "/repo/.gitignore", atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/repo")
        try FileManager.default.createSymbolicLink(atPath: root + "/link2", withDestinationPath: root + "/project/.claude")
    }

    // spectra-scenario: instagram-archive / Where the output goes / output directories
    @Test(arguments: [
        ("plain/out", true), ("repo/out", false), ("repo", false), ("repo/ignored/out", true), ("repo/.git", false),
        ("link/out", false), ("link/ignored/out", true), ("project/.claude/rules", false), ("project/.Claude/out", false), ("plain/.CLAUDE/out", false),
        ("link2", false), ("link2/out", false), ("plain/../repo/out", false), ("project/.claude-archive", true),
    ])
    func `Only a directory that git and agents leave alone is accepted`(path: String, accepted: Bool) {
        let existed = FileManager.default.fileExists(atPath: root + "/" + path)
        if accepted {
            #expect(throws: Never.self) { try OutputLocation.check(directory: root + "/" + path, fileNames: ["a.md"]) }
        } else {
            #expect(throws: OutputLocation.Refusal.self) { try OutputLocation.check(directory: root + "/" + path, fileNames: ["a.md"]) }
        }
        #expect(FileManager.default.fileExists(atPath: root + "/" + path) == existed)
    }

    @Test func `An ignore rule has to cover every name`() throws {
        try "*-incomplete.md\n".write(toFile: root + "/repo/.gitignore", atomically: true, encoding: .utf8)
        #expect(throws: OutputLocation.Refusal.self) {
            try OutputLocation.check(directory: root + "/repo/out", fileNames: ["a-incomplete.md", "a.md"])
        }
    }

    // spectra-scenario: instagram-archive / Where the output goes / the written file
    @Test func `The file is private and never replaced`() throws {
        let directory = root + "/plain/new/out"
        let location = try OutputLocation(directory, fileNames: ["a.md"])
        try location.publish("first", as: "a.md")
        #expect(throws: OutputLocation.Refusal.self) { try location.publish("second", as: "a.md") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory) == ["a.md"])
        #expect(try String(contentsOfFile: directory + "/a.md", encoding: .utf8) == "first")
        let mode = { try FileManager.default.attributesOfItem(atPath: $0)[.posixPermissions] as? Int }
        #expect(try mode(directory + "/a.md") == 0o600)
        #expect(try mode(directory) == 0o700)
    }
}
