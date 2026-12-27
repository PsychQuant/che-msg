import Darwin
import Foundation
import Testing
@testable import InstagramArchiveCore

@Suite struct OutputLocationTests {
    let scratch: ScratchDirectory
    var root: String { scratch.url.path }

    init() throws {
        scratch = try ScratchDirectory()
        for path in ["plain", "repo", "project/.claude/rules", "project/.claude-archive"] { _ = try scratch.directory(path) }
        try PublicationTests.run("/usr/bin/git", ["init", "-q", root + "/repo"])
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

    // spectra-scenario: instagram-archive / Where the output goes / what git answers
    @Test func `Only the answer that there is no repository means that there is none`() throws {
        _ = try scratch.directory("broken/out")
        try "gitdir: /nowhere/moved\n".write(toFile: root + "/broken/.git", atomically: true, encoding: .utf8)
        #expect(throws: OutputLocation.Refusal.self) { try OutputLocation.check(directory: root + "/broken/out", fileNames: ["a.md"]) }
    }

    // spectra-scenario: instagram-archive / Where the output goes / what git answers
    @Test func `Every work tree around the directory has to ignore the file`() throws {
        _ = try scratch.directory("repo/inner")
        try PublicationTests.run("/usr/bin/git", ["init", "-q", root + "/repo/inner"])
        try "out/\n".write(toFile: root + "/repo/inner/.git/info/exclude", atomically: true, encoding: .utf8)
        let check = { try OutputLocation.check(directory: root + "/repo/inner/out", fileNames: ["a.md"]) }
        #expect(throws: OutputLocation.Refusal.self) { try check() }
        try "inner/\n".write(toFile: root + "/repo/.gitignore", atomically: true, encoding: .utf8)
        #expect(throws: Never.self) { try check() }
    }

    // spectra-scenario: instagram-archive / Where the output goes / not a directory
    @Test(arguments: ["pipe", "link to pipe", "file"])
    func `What is not a directory is refused at once`(what: String) throws {
        let path = root + "/plain/thing"
        if what == "file" { FileManager.default.createFile(atPath: path, contents: nil) } else { try #require(mkfifo(path, 0o600) == 0) }
        try FileManager.default.createSymbolicLink(atPath: root + "/thing", withDestinationPath: path)
        // Something that waits for a writer gets one, so that a failure of this test ends.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { close(open(path, O_WRONLY | O_NONBLOCK)) }
        let start = ContinuousClock.now
        let error = #expect(throws: OutputLocation.Refusal.self) {
            try OutputLocation(what.hasPrefix("link") ? root + "/thing" : path, fileNames: ["a.md"])
        }
        #expect(ContinuousClock.now - start < .seconds(4))
        #expect(error?.description.contains("不是目錄") == true)
    }

    // spectra-scenario: instagram-archive / The place changes while the conversation is read / at the last moment
    @Test(arguments: ["/project/.claude/moved", "/repo/moved", "/moved"])
    func `A directory that moves as the file gets its name keeps no file`(target: String) throws {
        let location = try OutputLocation(root + "/plain", fileNames: ["a.md"])
        #expect(throws: OutputLocation.Refusal.self) {
            try location.publish("text", as: "a.md") {
                try? FileManager.default.moveItem(atPath: root + "/plain", toPath: root + target)
                try? FileManager.default.createDirectory(atPath: root + "/plain", withIntermediateDirectories: true)
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root + target) == [])
        #expect(try FileManager.default.contentsOfDirectory(atPath: root + "/plain") == [])
    }

    @Test func `A file that has taken the name since is not removed`() throws {
        let location = try OutputLocation(root + "/plain", fileNames: ["a.md"])
        #expect(throws: OutputLocation.Refusal.self) {
            try location.publish("text", as: "a.md", afterNaming: {
                try? FileManager.default.moveItem(atPath: root + "/plain/a.md", toPath: root + "/plain/b.md")
                try? "other".write(toFile: root + "/plain/a.md", atomically: false, encoding: .utf8)
                try? FileManager.default.moveItem(atPath: root + "/plain", toPath: root + "/moved")
            })
        }
        #expect(try String(contentsOfFile: root + "/moved/a.md", encoding: .utf8) == "other")
    }

    #if compiler(>=6.2)
    // spectra-scenario: instagram-archive / Where the output goes / the mode of the file
    @Test func `The file can be read by its owner whatever the umask is`() async {
        // In a process of its own, because the umask belongs to the whole process.
        await #expect(processExitsWith: .success) {
            let scratch = try ScratchDirectory()
            let location = try OutputLocation(scratch.url.path, fileNames: ["a.md"])
            umask(0o777)
            try location.publish("text", as: "a.md")
            let file = scratch.url.path + "/a.md"
            #expect(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int == 0o600)
        }
    }
    #endif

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
