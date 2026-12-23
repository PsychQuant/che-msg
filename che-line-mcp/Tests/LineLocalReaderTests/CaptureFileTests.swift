import Darwin
import Foundation
import Testing
@testable import LineLocalReader

struct CaptureFileTests {
    // spectra-scenario: line-ax-export / Publish the new file privately
    @Test func publishOnlyTheGeneratedDownload() throws {
        try withScratch { root in
            let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: false,
                                                   attributes: [.posixPermissions: 0o755])
            let old = downloads.appendingPathComponent("unrelated.txt")
            try Data("untouched".utf8).write(to: old)
            let file = try CaptureFile(support: root)
            let published = file.file
            try file.useDownloads(in: downloads)
            #expect(file.file.deletingLastPathComponent().path == downloads.path)
            #expect(file.file.lastPathComponent == published.lastPathComponent)
            #expect(try file.verify() == nil)
            let data = Data("2026.12.14 星期一\n08:00 測試訊息\n".utf8)
            try data.write(to: file.file)
            #expect(try file.verify() == nil)
            #expect(!FileManager.default.fileExists(atPath: published.path))
            #expect(try file.verify()?.messages == 1)
            #expect(try Data(contentsOf: published) == data)
            #expect(!FileManager.default.fileExists(atPath: file.file.path))
            #expect(try Data(contentsOf: old) == Data("untouched".utf8))
            var info = stat()
            #expect(lstat(published.path, &info) == 0 && info.st_mode & 0o777 == 0o600)
            #expect(lstat(published.deletingLastPathComponent().path, &info) == 0 && info.st_mode & 0o777 == 0o700)
        }
    }

    @Test func refuseDownloadCollisionAndChangedDirectory() throws {
        try withScratch { root in
            let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: false)
            let file = try CaptureFile(support: root)
            let final = file.file
            try file.useDownloads(in: downloads)
            let data = Data("2026.12.14 星期一\n08:00 測試\n".utf8)
            try data.write(to: file.file)
            #expect(try file.verify() == nil)
            try Data("keep".utf8).write(to: final)
            #expect(throws: ReadFailure("output_exists")) { try file.verify() }
            #expect(try Data(contentsOf: final) == Data("keep".utf8))
            try FileManager.default.moveItem(at: downloads, to: root.appendingPathComponent("changed"))
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: false)
            #expect(throws: ReadFailure("unsafe_output")) { try file.requireAbsent() }
        }
    }

    @Test func refuseAliasesAndInvalidDownloadContent() throws {
        try withScratch { root in
            let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
            let alias = root.appendingPathComponent("alias")
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: downloads)
            let file = try CaptureFile(support: root)
            let final = file.file
            #expect(throws: ReadFailure("unsafe_output")) { try file.useDownloads(in: alias) }
            try file.useDownloads(in: downloads)
            try Data("not a chat".utf8).write(to: file.file)
            #expect(try file.verify() == nil)
            #expect(throws: ReadFailure("unsupported_export")) { try file.verify() }
            #expect(!FileManager.default.fileExists(atPath: final.path))
        }
    }

    @Test func independentCapturesCannotRace() throws {
        try withScratch { root in
            let first = try CaptureFile(support: root)
            let second = try CaptureFile(support: root)
            try first.exclusively { () -> Void in
                #expect(throws: ReadFailure("capture_busy")) { try second.exclusively {} }
            }
            try second.exclusively {}
        }
    }

    @Test func onlyANewPrivateStableFileCanSucceed() throws {
        try withScratch { root in
            let dest = try CaptureFile(support: root)
            #expect(dest.file.pathExtension == "txt")
            #expect(UUID(uuidString: dest.file.deletingPathExtension().lastPathComponent) != nil)
            try dest.requireAbsent()
            #expect(try dest.verify() == nil)
            try Data("[LINE] 與讀書會的聊天記錄\n2026/12/11\n09:00\t王\t範例".utf8).write(to: dest.file)
            #expect(throws: ReadFailure("output_exists")) { try dest.requireAbsent() }
            #expect(try dest.verify() == nil)
            let verified = try #require(try dest.verify())
            #expect(verified.messages == 1 && verified.skipped == 0)
            var info = stat()
            #expect(lstat(dest.file.path, &info) == 0 && info.st_mode & 0o777 == 0o600)
        }
    }

    @Test func onlyPublishVerifiedStagedChatAndNeverReplace() throws {
        try withScratch { root in
            let exports = root.appendingPathComponent("che-line-mcp/exports", isDirectory: true)
            var stage: URL?
            do {
                let dest = try CaptureFile(support: root, staging: true)
                let folder = dest.file.deletingLastPathComponent()
                try #require(folder.deletingLastPathComponent().path == exports.path)
                #expect(folder.lastPathComponent.hasPrefix("LINE-"))
                stage = folder
                let final = exports.appendingPathComponent(dest.file.lastPathComponent)
                let body = Data("[LINE] Chat history with Room\n2026/12/12\n10:01\tA\tOK".utf8)
                try body.write(to: dest.file)
                #expect(try dest.verify() == nil)
                #expect(!FileManager.default.fileExists(atPath: final.path))
                #expect(try dest.verify()?.messages == 1)
                #expect(try Data(contentsOf: final) == body)
                #expect(!FileManager.default.fileExists(atPath: dest.file.path))
                let duplicate = try CaptureFile(support: root, staging: true)
                let conflict = exports.appendingPathComponent(duplicate.file.lastPathComponent)
                try Data("keep".utf8).write(to: conflict)
                #expect(throws: ReadFailure("output_exists")) { try duplicate.requireAbsent() }
                #expect(try Data(contentsOf: conflict) == Data("keep".utf8))
            }
            let path = try #require(stage?.path)
            #expect(!FileManager.default.fileExists(atPath: path))
        }
    }

    @Test func resumeDelayedLINEWriteWithoutOpeningAnExistingExport() throws {
        try withScratch { root in
            let token: String
            let folder: URL
            let final: URL
            do {
                let first = try CaptureFile(support: root, staging: true)
                token = try #require(first.stagingName)
                folder = first.file.deletingLastPathComponent()
                final = folder.deletingLastPathComponent().appendingPathComponent(first.file.lastPathComponent)
                try Data().write(to: first.file)
                #expect(try first.verify() == nil)
                try Data("2026.12.14 星期一\n08:00 同學 早安\n08:00 同學 早安\n".utf8).write(to: first.file)
            }
            do {
                let recovered = try CaptureFile(support: root, resuming: token)
                #expect(try recovered.verify() == nil)
                let result = try #require(try recovered.verify())
                #expect(result.messages == 2 && result.skipped == 0)
            }
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            #expect(FileManager.default.fileExists(atPath: final.path))
            #expect(try ExportReader(root: final).snapshot().chats.first?.messages.count == 2)
            #expect(throws: ReadFailure("unsafe_output")) { try CaptureFile(support: root, resuming: token) }
        }
    }

    @Test func aNonemptyFirstChunkIsNotEnoughToPublish() throws {
        try withScratch { root in
            let dest = try CaptureFile(support: root, staging: true)
            let body = "2026.12.14 星期一\n08:00 初始內容\n"
            try Data(body.utf8).write(to: dest.file)
            #expect(try dest.verify(minimumQuiet: .seconds(2)) == nil)
            #expect(try dest.verify(minimumQuiet: .seconds(2)) == nil)
            try Data((body + "09:00 後續內容\n").utf8).write(to: dest.file)
            #expect(try dest.verify(minimumQuiet: .seconds(2)) == nil)
            #expect(try dest.verify()?.messages == 2)
        }
    }

    @Test func noRecoveryFromAmbiguousOrUntrustedFolder() throws {
        try withScratch { root in
            let original = try CaptureFile(support: root, staging: true)
            let token = try #require(original.stagingName)
            let stage = original.file.deletingLastPathComponent()
            for candidate in ["", "../" + token, "LINE-not-a-uuid", "exports", stage.path, token] {
                #expect(throws: ReadFailure("unsafe_output")) { try CaptureFile(support: root, resuming: candidate) }
            }
            try Data("do not change".utf8).write(to: original.file)
            try Data().write(to: stage.appendingPathComponent("another.txt"))
            #expect(throws: ReadFailure("unsafe_output")) { try CaptureFile(support: root, resuming: token) }
        }
    }

    @Test func refuseChangedDirectoryOrLink() throws {
        try withScratch { root in
            let dest = try CaptureFile(support: root)
            let other = root.appendingPathComponent("other.txt")
            try Data("private".utf8).write(to: other)
            try FileManager.default.createSymbolicLink(at: dest.file, withDestinationURL: other)
            #expect(throws: ReadFailure("unsafe_output")) { try dest.verify() }
            let dir = dest.file.deletingLastPathComponent()
            try FileManager.default.moveItem(at: dir, to: root.appendingPathComponent("moved"))
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            #expect(throws: ReadFailure("unsafe_output")) { try dest.requireAbsent() }
        }
    }
}
