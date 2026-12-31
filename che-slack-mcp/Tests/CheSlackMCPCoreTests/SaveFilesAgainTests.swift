import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Saving again": a second run, and calls that stop.
@Suite("save_files again", .timeLimit(.minutes(1)))
struct SaveFilesAgainTests {
    static let page = "text/html; charset=utf-8"

    // spectra-scenario: slack-files / A second run / what is fetched again
    @Test("spec: an uploaded file of the listed size is not fetched again, one of another size is")
    func uploads() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.uploaded("F2", channels: ["C01"])],
                                       ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("abc")])
        _ = try await SaveFiles.run(transport, output)
        try Data("ab".utf8).write(to: output.url.appendingPathComponent("T01/C01/files/a-F2.png"))

        let answer = try await SaveFiles.run(transport, output)

        #expect(answer.status("F1") == "skipped")
        #expect(answer.status("F2") == "saved")
        #expect(try output.read("T01/C01/files/a-F2.png") == "abc")
        #expect(transport.downloads == ["F1", "F2", "F2"])
        #expect(SaveFiles.saved(output).count == 2)
    }

    // spectra-scenario: slack-files / A canvas fetched again / unchanged, changed and empty
    @Test("spec: a canvas is fetched again; the same leaves the file, another replaces it, an empty one never does")
    func canvases() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let path = "T01/C01/files/Plan-F1.html"
        let transport = FilesTransport([FilesFake.canvas("F1")], ["F1": FilesTransport.body("one", type: Self.page)])
        _ = try await SaveFiles.run(transport, output)
        let inode = try Self.inode(output, path)

        #expect(try await SaveFiles.run(transport, output).status("F1") == "skipped")
        #expect(try Self.inode(output, path) == inode)

        transport.set("F1", FilesTransport.body("two", type: Self.page))
        let changed = try await SaveFiles.run(transport, output)
        #expect(changed.status("F1") == "saved")
        #expect(try output.read(path) == "two")

        transport.set("F1", FilesTransport.body("", type: Self.page))
        let empty = try await SaveFiles.run(transport, output)
        #expect(empty.status("F1") == "failed")
        #expect(empty.reason("F1").contains("empty"))
        #expect(try output.read(path) == "two")
        #expect(SaveFiles.saved(output) == [path])
    }

    static func inode(_ output: TemporaryDirectory, _ path: String) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: output.url.appendingPathComponent(path).path)
        return try #require((attributes[.systemFileNumber] as? NSNumber)?.intValue)
    }

    @Test("an empty canvas not saved before is saved empty, and the answer says so")
    func emptyCanvas() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let answer = try await SaveFiles.run(FilesTransport([FilesFake.canvas("F1")],
                                                            ["F1": FilesTransport.body("", type: "text/plain")]), output)
        #expect(answer.status("F1") == "saved")
        #expect((answer.file("F1")["note"] as? String)?.contains("empty") == true)
        #expect(try output.read("T01/C01/files/Plan-F1.txt") == "")
    }

    // spectra-scenario: slack-files / A call that stops / what ends it and what the next call does
    @Test("spec: a used-up budget ends the call between two files, and the next call goes on", arguments: [
        ("request_budget", FileSaveLimits(requests: 2)), ("byte_budget", FileSaveLimits(bytes: 7)),
    ])
    func budgets(reason: String, limits: FileSaveLimits) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let ids = (1...5).map { "F\($0)" }
        let transport = FilesTransport(ids.map { FilesFake.uploaded($0, channels: ["C01"]) },
                                       Dictionary(uniqueKeysWithValues: ids.map { ($0, FilesTransport.body("abc")) }))

        let first = try await SaveFiles.run(transport, output, limits: limits)
        #expect(first.stopped == reason)
        #expect(first.left == 3)
        #expect(first.complete == false)
        #expect(first.note.contains("again"))
        #expect(!first.note.contains("canvas") && !first.note.contains("failed"), "\(first.note)")
        #expect(transport.downloads == ["F1", "F2"])

        _ = try await SaveFiles.run(transport, output, limits: limits)
        let last = try await SaveFiles.run(transport, output, limits: limits)
        #expect(last.stopped == nil)
        #expect(last.complete == true)
        #expect(transport.downloads == ids)
    }

    @Test("the time limit ends the call between two files; at least one file is fetched")
    func time() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.uploaded("F2", channels: ["C01"])],
                                       ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("abc")])
        // Each download takes 301 seconds.
        let result = try await SaveFiles.result(transport, output, now: {
            Date(timeIntervalSince1970: 1_793_500_000 + 301 * Double(transport.downloads.count))
        })
        let answer = try SaveAnswer(result)
        #expect(answer.stopped == "time_budget")
        #expect(answer.left == 1)
        #expect(transport.downloads == ["F1"])
    }

    @Test("canvases saved before come after new files, the one checked longest ago first")
    func canvasOrder() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.canvas("F1"), FilesFake.canvas("F2")],
                                       ["F1": FilesTransport.body("1", type: Self.page), "F2": FilesTransport.body("2", type: Self.page)])
        _ = try await SaveFiles.run(transport, output)
        for (id, age) in [("F1", 100.0), ("F2", 200.0)] {
            try FileManager.default.setAttributes([.modificationDate: Date() - age],
                                                  ofItemAtPath: output.url.appendingPathComponent("T01/C01/files/Plan-\(id).html").path)
        }
        transport.list([FilesFake.canvas("F1"), FilesFake.canvas("F2"), FilesFake.canvas("F3")])
        transport.set("F3", FilesTransport.body("3", type: Self.page))

        let two = try await SaveFiles.run(transport, output, limits: FileSaveLimits(requests: 2))
        #expect(two.note.contains("1 of them is a canvas already saved"), "\(two.note)")
        #expect(two.note.contains("complete stays false"))
        _ = try await SaveFiles.run(transport, output, limits: FileSaveLimits(requests: 1))

        #expect(transport.downloads == ["F1", "F2", "F3", "F2", "F1"])
    }

    @Test("a rate limit that lasts ends the call with what was saved")
    func rateLimit() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.uploaded("F2", channels: ["C01"])],
                                       ["F1": FilesTransport.body("abc"),
                                        "F2": .response(status: 429, headers: ["Retry-After": "9"], body: "")])
        let answer = try await SaveFiles.run(transport, output)
        #expect(answer.stopped == "rate_limited")
        #expect(answer.object["retry_after_seconds"] as? Int == 9)
        #expect(answer.left == 1)
        #expect(answer.status("F1") == "saved")
    }

    @Test("a list longer than a call reads is said to be unfinished")
    func longList() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C01"])], ["F1": FilesTransport.body("abc")])
        let answer = try await SaveFiles.run(transport, output, limits: FileSaveLimits(listPages: 1))
        #expect(answer.object["listing_complete"] as? Bool == false)
        #expect(answer.complete == false)
        #expect(answer.note.contains("conversation_id"))
        #expect(answer.status("F1") == "saved")
    }

    @Test("a file that is not saved yet comes before a copy to replace, whatever the order of the list")
    func missingFirst() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C01"])], ["F1": FilesTransport.body("abc")])
        _ = try await SaveFiles.run(transport, output)
        transport.list([FilesFake.uploaded("F1", size: 4, channels: ["C01"]), FilesFake.uploaded("F2", channels: ["C01"])])
        transport.set("F2", FilesTransport.body("abc"))
        _ = try await SaveFiles.run(transport, output, limits: FileSaveLimits(requests: 1))
        #expect(transport.downloads == ["F1", "F2"])
    }

    @Test("when files failed and others are left, the note says that they are tried again and how to leave them out")
    func failuresInTheWay() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport(["F1", "F2"].map { FilesFake.uploaded($0, channels: ["C01"]) })
        let answer = try await SaveFiles.run(transport, output, limits: FileSaveLimits(requests: 1))
        #expect(answer.left == 1)
        #expect(answer.note.contains("failed") && answer.note.contains("file_ids"), "\(answer.note)")
    }
}
