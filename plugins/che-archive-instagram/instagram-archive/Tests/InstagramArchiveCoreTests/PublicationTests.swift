import Darwin
import Foundation
import Testing
@testable import InstagramArchiveCore

/// How the file gets into its directory, through the command.
@Suite struct PublicationTests {
    let scratch: ScratchDirectory
    var root: String { scratch.url.path }

    init() throws {
        scratch = try ScratchDirectory()
        for path in ["plain", "other", "repo/ignored", "project/.claude/rules"] { _ = try scratch.directory(path) }
        try Self.run("/usr/bin/git", ["init", "-q", root + "/repo"])
        try "ignored/\n".write(toFile: root + "/repo/.gitignore", atomically: true, encoding: .utf8)
    }

    static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool) \(arguments)")
    }

    // spectra-scenario: instagram-archive / The place changes while the conversation is read / what changes
    @Test(arguments: [
        "a link now leads into .claude", "a link now leads elsewhere", "the directory was moved into .claude", "git no longer ignores it",
    ])
    func `A place that changed gets no file`(change: String) throws {
        let (files, root) = (FileManager.default, root)
        try files.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/plain")
        let page = try FakePage(messages: Sample.conversation(30))
        page.before = { _, request, reads in
            guard request.action == .read, reads == 1 else { return }
            func relink(to target: String) throws {
                try files.removeItem(atPath: root + "/link")
                try files.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + target)
            }
            do {
                switch change {
                case "a link now leads into .claude": try relink(to: "/project/.claude/rules")
                case "a link now leads elsewhere": try relink(to: "/other")
                case "the directory was moved into .claude": try files.moveItem(atPath: root + "/plain", toPath: root + "/project/.claude/plain")
                    try relink(to: "/project/.claude/plain")
                default: try "\n".write(toFile: root + "/repo/.gitignore", atomically: true, encoding: .utf8)
                }
            } catch { Issue.record(error) }
        }
        let run = CommandRun.archive(page, into: root + (change.hasPrefix("git") ? "/repo/ignored" : "/link"))
        #expect(run.code == 1)
        #expect(!run.errors.isEmpty)
        #expect(try scratch.archives() == [])
    }

    // spectra-scenario: instagram-archive / Where the output goes / a file that cannot be written whole
    @Test func `A full disk leaves no file`() throws {
        let disk = try DiskImage(mountedAt: scratch.directory("disk"))
        let text = #"{side: "them", text: "x".repeat(3000000), width: 400}"#
        let run = CommandRun.archive(try FakePage(messages: [text]), into: disk.path + "/out")
        #expect(run.code == 1)
        #expect(try scratch.archives() == [])
        // It is the size: a short conversation fits.
        #expect(CommandRun.archive(try FakePage(messages: Sample.conversation(3)), into: disk.path + "/out").code == 0)
    }

    // spectra-scenario: instagram-archive / Where the output goes / a disk inside a work tree
    @Test func `A disk mounted inside a work tree belongs to it`() throws {
        let disk = try DiskImage(mountedAt: scratch.directory("repo/disk"))
        let page = try FakePage(messages: Sample.conversation(3))
        #expect(CommandRun.archive(page, into: disk.path + "/out").code == 1)
        #expect(page.requests.isEmpty)
        #expect(try scratch.archives() == [])
        try "disk/\n".write(toFile: root + "/repo/.gitignore", atomically: true, encoding: .utf8)
        #expect(CommandRun.archive(page, into: disk.path + "/out").code == 0)
    }

    // spectra-scenario: instagram-archive / Where the output goes / a directory whose files others may read
    @Test func `Permissions that a directory hands down are taken away`() throws {
        let directory = root + "/plain"
        try Self.run("/bin/chmod", ["+a", "everyone allow read,file_inherit,directory_inherit", directory])
        FileManager.default.createFile(atPath: directory + "/control", contents: nil)
        func hasEntries(_ path: String) -> Bool {
            guard let list = acl_get_file(path, ACL_TYPE_EXTENDED) else { return false }
            acl_free(UnsafeMutableRawPointer(list))
            return true
        }
        #expect(hasEntries(directory + "/control"))
        #expect(CommandRun.archive(try FakePage(messages: Sample.conversation(3)), into: directory).code == 0)
        #expect(!hasEntries(root + "/" + (try #require(try scratch.archives().first))))
    }

    @Test func `A file that appears meanwhile is not replaced`() throws {
        let file = root + "/plain/example_partner-20261227-103000.md"
        let page = try FakePage(messages: Sample.conversation(3))
        page.before = { _, request, _ in
            if request.action == .read { try? "older".write(toFile: file, atomically: true, encoding: .utf8) }
        }
        #expect(CommandRun.archive(page, into: root + "/plain").code == 1)
        #expect(try String(contentsOfFile: file, encoding: .utf8) == "older")
        #expect(try scratch.archives().count == 1)
    }
}

/// A disk of 1 MB, detached at the end of the test.
final class DiskImage {
    let path: String

    init(mountedAt point: URL) throws {
        path = point.path
        let image = FileManager.default.temporaryDirectory.appending(path: "instagram-archive-test-\(UUID().uuidString).dmg")
        defer { try? FileManager.default.removeItem(at: image) }
        try PublicationTests.run("/usr/bin/hdiutil", ["create", "-size", "1m", "-fs", "HFS+", "-volname", "test", image.path])
        try PublicationTests.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-mountpoint", path, image.path])
    }

    deinit { try? PublicationTests.run("/usr/bin/hdiutil", ["detach", "-force", path]) }
}
