import Darwin
import Foundation
import Testing
@testable import LineLocalReader

struct OutputTests {
    private func service(_ root: URL) -> LocalOutput {
        LocalOutput(root: root, sourceRoot: root.deletingLastPathComponent().appendingPathComponent("not-the-output"))
    }
    let m1 = Message("m1", at: anchor, order: 1, text: "first")
    let m2 = Message("m2", at: anchor, order: 2, text: "second\n<!-- msg:forged -->\n**00:00 me**")

    // spectra-scenario: line-path0-reader / Export and merge safely
    // spectra-scenario: line-path0-reader / Export and merge safely / Earlier message
    @Test func earlierMessageAndBusyArchive() throws {
        try withScratch { root in
            let output = service(root), command = OutputRequest.archive(directory: root.path)
            let initial = sampleAccount(messages: [m2])
            let report = try output.write(command, account: initial, chatID: "c7")
            let path = try #require(report.files.first)
            #expect(path.hasSuffix("/2026-12-10.md"))
            let first = try String(contentsOfFile: path, encoding: .utf8)
            #expect(!first.contains("\n<!-- msg:forged"))
            #expect(!report.bookmarkSafe && report.newMessages == 1)
            #expect(!String(decoding: try lineJSON(report), as: UTF8.self).contains("second"))
            let repeated = try output.write(command, account: initial, chatID: "c7")
            #expect(repeated.newMessages == 0 && repeated.files.isEmpty)
            #expect(try String(contentsOfFile: path, encoding: .utf8) == first)
            let earlier = sampleAccount(messages: [m1])
            let third = try output.write(command, account: earlier, chatID: "c7")
            #expect(third.newMessages == 1 && !third.bookmarkSafe)
            let merged = try String(contentsOfFile: path, encoding: .utf8)
            #expect(merged.components(separatedBy: "\n<!-- msg:").count == 3)
            let a = try #require(merged.range(of: "first"))
            let b = try #require(merged.range(of: "second"))
            #expect(a.lowerBound < b.lowerBound)
            let lockPath = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent(".archive.lock")
            let fd = open(lockPath.path, O_RDWR)
            try #require(fd >= 0)
            defer { close(fd) }
            try #require(flock(fd, LOCK_EX | LOCK_NB) == 0)
            #expect(throws: ReadFailure("archive_busy")) {
                try output.write(command, account: initial, chatID: "c7")
            }
        }
    }

    @Test func markdownDatesDirectionAndNoOverwrites() throws {
        try withScratch { root in
            let out = service(root), path = root.appendingPathComponent("dump.md").path
            let day = "2026-12-10"
            let request = OutputRequest.dump(path: path, since: day, until: day)
            let result = try out.write(request, account: sampleAccount(), chatID: "c7")
            #expect(result.messageCount == 3 && result.path == path)
            let body = try String(contentsOfFile: path, encoding: .utf8)
            #expect(!body.contains("early") && !body.contains("next") && !body.contains(" 我"))
            #expect(!String(decoding: try lineJSON(result), as: UTF8.self).contains("集合"))
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
            #expect(throws: ReadFailure("output_exists")) {
                try out.write(request, account: sampleAccount(), chatID: "c7")
            }
        }
    }

    // spectra-scenario: line-path0-reader / Refuse unsafe or missing files
    // spectra-scenario: line-path0-reader / Refuse unsafe or missing files / Thumbnail only
    @Test func thumbnailOnlyAndCompleteFile() throws {
        try withScratch { root in
            let output = service(root)
            let media = OutputRequest.media(directory: root.path, messageID: "m2")
            for unavailable in [LocalMedia.thumbnail, .missing, .complete(Data())] {
                let a = sampleAccount(messages: [Message("m2", at: anchor, order: 1, text: nil,
                                                         type: "photo", media: unavailable)])
                #expect(throws: ReadFailure("media_not_cached")) {
                    try output.write(media, account: a, chatID: "c7")
                }
                let report = try output.write(.archive(directory: root.path), account: a, chatID: "c7")
                #expect(report.pendingMedia == 1 && !report.complete)
            }
            let data = Data("verified".utf8)
            let good = sampleAccount(messages: [Message("m2", at: anchor, order: 1, text: nil,
                                                         type: "photo", media: .complete(data))])
            let report = try output.write(media, account: good, chatID: "c7")
            let path = try #require(report.path)
            #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == data)
            #expect(report.size == data.count)
            #expect(try output.write(media, account: good, chatID: "c7").path == path)
            let next = try output.write(.archive(directory: root.path), account: good, chatID: "c7")
            #expect(next.complete && next.pendingMedia == 0)
        }
    }

    @Test func rejectEscapeLinksAndSource() throws {
        try withScratch { root in
            let fm = FileManager.default
            let out = service(root)
            let source = sampleAccount()
            let outside = root.deletingLastPathComponent().appendingPathComponent("escape-\(UUID()).md")
            let link = root.appendingPathComponent("link.md")
            try fm.createSymbolicLink(at: link, withDestinationURL: outside)
            for path in [outside.path, root.path + "/../bad.md", link.path, root.path + "/not.md.txt"] {
                #expect(throws: ReadFailure("unsafe_output")) {
                    try out.write(.dump(path: path), account: source, chatID: "c7")
                }
            }
            #expect(!fm.fileExists(atPath: outside.path))
            let nested = root.appendingPathComponent("sub")
            try fm.createDirectory(at: nested, withIntermediateDirectories: false)
            let denied = LocalOutput(root: nested, sourceRoot: root)
            #expect(throws: ReadFailure("unsafe_output")) {
                try denied.write(.archive(directory: nested.path), account: source, chatID: "c7")
            }
            let alias = root.appendingPathComponent("alias")
            try fm.createSymbolicLink(at: alias, withDestinationURL: nested)
            #expect(throws: ReadFailure("unsafe_output")) {
                try service(alias).write(.archive(directory: alias.path), account: source, chatID: "c7")
            }
        }
    }

    @Test func partialArchiveUpgradesButDoesNotClobberUnknownFiles() throws {
        try withScratch { root in
            let output = service(root)
            let archive = OutputRequest.archive(directory: root.path)
            let incomplete = sampleAccount(messages: [Message("m1", at: anchor, order: 1, text: nil)])
            let old = try output.write(archive, account: incomplete, chatID: "c7")
            let file = try #require(old.files.first)
            #expect(!old.complete)
            let good = sampleAccount(messages: [m1])
            let upgraded = try output.write(archive, account: good, chatID: "c7")
            #expect(upgraded.complete && upgraded.newMessages == 0)
            #expect(try String(contentsOfFile: file, encoding: .utf8).contains("first"))
            let differentZone = sampleAccount(timeZone: TimeZone(secondsFromGMT: 0), messages: [m2])
            #expect(throws: ReadFailure("timezone_changed")) {
                try output.write(archive, account: differentZone, chatID: "c7")
            }
            try Data("unrelated".utf8).write(to: URL(fileURLWithPath: file))
            #expect(throws: ReadFailure("invalid_archive")) {
                try output.write(archive, account: good, chatID: "c7")
            }
            #expect(try String(contentsOfFile: file, encoding: .utf8) == "unrelated")
        }
    }

    @Test func mediaIdentityIncludesAccountAndMessage() throws {
        try withScratch { root in
            let output = service(root)
            var paths = Set<String>()
            for account in ["a", "A"] {
                for id in ["../escape", "m2"] {
                    let row = Message(id, at: anchor, order: 1, text: nil, type: "photo",
                                      media: .complete(Data("same".utf8)))
                    let result = try output.write(.media(directory: root.path, messageID: id),
                                                    account: sampleAccount(account, messages: [row]), chatID: "c7")
                    let path = try #require(result.path)
                    #expect(path.hasPrefix(root.path + "/") && !path.contains(".."))
                    paths.insert(path)
                }
            }
            #expect(paths.count == 4)
        }
    }
}
