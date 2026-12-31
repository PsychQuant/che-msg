import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Downloads that are not the file": answers with status
/// 200 told from the file by their content type, and copies that are kept.
@Suite("save_files answers", .timeLimit(.minutes(1)))
struct SaveFilesAnswerTests {
    static let page = "text/html; charset=utf-8"
    static let error = #"{"ok":false,"error":"not_authed"}"#

    /// An uploaded file for which Slack lists no size.
    static func unsized(_ name: String, mimetype: String?) -> String {
        #"{"id":"F1","name":"\#(name)","mode":"hosted","channels":["C01"],"url_private":"\#(FilesFake.privateURL("F1"))""#
            + (mimetype.map { #","mimetype":"\#($0)""# } ?? "") + "}"
    }

    // spectra-scenario: slack-files / The content type of an answer / what each file may be
    @Test("spec: a file is saved only when the answer's content type can be its own", arguments: [
        (FilesFake.canvas("F1"), "text/html", "x", true),
        (FilesFake.canvas("F1"), "application/xhtml+xml", "x", true),
        (FilesFake.canvas("F1"), "text/plain", "x", true),
        (FilesFake.canvas("F1"), "application/json", error, false),
        (FilesFake.canvas("F1"), "image/png", "x", false),
        (FilesFake.uploaded("F1", channels: ["C01"]), "application/json", "[1]", false),
        (FilesFake.uploaded("F1", channels: ["C01"]), "application/xhtml+xml", "<a>", false),
        (FilesFake.uploaded("F1", channels: ["C01"]), "application/octet-stream", "abc", true),
        (FilesFake.uploaded("F1", name: "a.json", channels: ["C01"], filetype: "json"), "application/json", "[1]", true),
        (FilesFake.uploaded("F1", name: "a.json", channels: ["C01"], filetype: "json"), "application/json", error, false),
        (unsized("a.png", mimetype: "image/png"), "image/png", "abc", true),
        (unsized("a.png", mimetype: "image/png"), "application/octet-stream", "abc", true),
        (unsized("a.png", mimetype: "image/png"), "text/plain", "oops", false),
        (unsized("a.png", mimetype: nil), "image/png", "abc", false),
        (unsized("a.json", mimetype: "application/json"), "application/json", error, false),
        (unsized("a.html", mimetype: "text/html"), "text/html", "<b>", false),
    ])
    func contentTypes(file: String, type: String, body: String, saved: Bool) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([file], ["F1": FilesTransport.body(body, type: type)])
        let answer = try await SaveFiles.run(transport, output)
        #expect(answer.status("F1") == (saved ? "saved" : "failed"), "\(answer.raw)")
        #expect(SaveFiles.saved(output).isEmpty == !saved)
        #expect(saved || !answer.reason("F1").isEmpty)
    }

    // spectra-scenario: slack-files / A copy that is kept / answers that do not replace a canvas
    @Test("spec: a suspicious answer does not replace the copy of a canvas", arguments: [
        ("application/json", error), ("application/xhtml+xml", #"<form action="/signin"></form>"#),
        ("text/plain", "error"), ("text/html", "<h1>Server Error</h1><script>report()</script>"),
    ])
    func copyKept(type: String, body: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.canvas("F1")], ["F1": FilesTransport.body("<p>good</p>", type: Self.page)])
        _ = try await SaveFiles.run(transport, output)
        transport.set("F1", FilesTransport.body(body, type: type))

        let answer = try await SaveFiles.run(transport, output)

        #expect(answer.status("F1") == "failed", "\(answer.raw)")
        #expect(try output.read("T01/C01/files/Plan-F1.html") == "<p>good</p>")
        #expect(SaveFiles.saved(output) == ["T01/C01/files/Plan-F1.html"])
    }

    @Test("a canvas that had a script before is replaced while the session is valid, and one that did not change is not asked about")
    func copyWithScript() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.canvas("F1")], ["F1": FilesTransport.body("<script>1</script>", type: Self.page)])
        _ = try await SaveFiles.run(transport, output)
        let asked = transport.methods.count { $0 == "auth.test" }
        #expect(try await SaveFiles.run(transport, output).status("F1") == "skipped")
        #expect(transport.methods.count { $0 == "auth.test" } == asked)

        transport.set("F1", FilesTransport.body("<script>2</script>", type: Self.page))
        #expect(try await SaveFiles.run(transport, output).status("F1") == "saved")
        #expect(try output.read("T01/C01/files/Plan-F1.html") == "<script>2</script>")
    }

    @Test("an empty copy of a canvas is replaced by any canvas that comes later, under a name with its extension", arguments: [
        ("text/html", "text/plain", "later", "Plan-F1.txt"), ("text/plain", "text/html", "<p>later</p>", "Plan-F1.html"),
        ("text/html", "text/html", "<script>later()</script>", "Plan-F1.html"),
    ])
    func emptyCopy(first: String, second: String, body: String, name: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.canvas("F1")], ["F1": FilesTransport.body("", type: first)])
        #expect(try await SaveFiles.run(transport, output).status("F1") == "saved")
        transport.set("F1", FilesTransport.body(body, type: second))

        let answer = try await SaveFiles.run(transport, output)

        #expect(answer.status("F1") == "saved", "\(answer.raw)")
        #expect(answer.path("F1") == "T01/C01/files/\(name)")
        #expect(SaveFiles.saved(output) == ["T01/C01/files/\(name)"])
        #expect(try output.read("T01/C01/files/\(name)") == body)
    }

    @Test("a filled copy that cannot be read is kept, whatever comes", arguments: ["<p>new</p>", "<script>new()</script>"])
    func unreadableCopy(body: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.canvas("F1")], ["F1": FilesTransport.body("<p>good</p>", type: Self.page)])
        _ = try await SaveFiles.run(transport, output)
        let file = output.url.appendingPathComponent("T01/C01/files/Plan-F1.html").path
        chmod(file, 0)
        transport.set("F1", FilesTransport.body(body, type: Self.page))

        let answer = try await SaveFiles.run(transport, output)

        chmod(file, 0o600)
        #expect(answer.status("F1") == "failed", "\(answer.raw)")
        #expect(answer.reason("F1").contains("could not be read"))
        #expect(try output.read("T01/C01/files/Plan-F1.html") == "<p>good</p>")
    }

    @Test("a copy whose extension somebody wrote in capitals is replaced under its own name, not deleted", arguments: ["", "<p>old</p>"])
    func capitalExtension(copy: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make("T01/C01/files", in: output)
        try Data(copy.utf8).write(to: output.url.appendingPathComponent("T01/C01/files/Plan-F1.HTML"))
        let transport = FilesTransport([FilesFake.canvas("F1")], ["F1": FilesTransport.body("<p>new</p>", type: Self.page)])

        let answer = try await SaveFiles.run(transport, output)

        #expect(answer.status("F1") == "saved", "\(answer.raw)")
        #expect(answer.path("F1") == "T01/C01/files/Plan-F1.HTML")
        #expect(SaveFiles.saved(output) == ["T01/C01/files/Plan-F1.HTML"])
        #expect(try output.read("T01/C01/files/Plan-F1.HTML") == "<p>new</p>")
    }

    // spectra-scenario: slack-files / A conversation asked for / files Slack returns for it
    @Test("spec: of the files Slack returns for a conversation, only those it says are there are used")
    func otherConversation() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let files = [FilesFake.uploaded("F1", name: "private.png", ims: ["D01"]), FilesFake.uploaded("F2"), FilesFake.uploaded("F3", groups: ["C01"])]
        let transport = FilesTransport(files, ["F1", "F2", "F3"].reduce(into: [:]) { $0[$1] = FilesTransport.body("abc") })
        let asked: [String: Value] = ["conversation_id": .string("C01")]

        let listed = try ListFilesToolTests.object(try await ListFilesToolTests.call(ListFilesToolTests.onePage(files), asked))
        #expect(ListFilesToolTests.ids(listed) == ["F3"])
        #expect(listed["undetermined_file_ids"] as? [String] == ["F1", "F2"])
        #expect((listed["note"] as? String)?.contains("this conversation") == true)
        #expect(!"\(listed)".contains("private.png"))
        #expect(listed["undetermined_files_left_out"] as? Int == 2)

        let answer = try await SaveFiles.run(transport, output, asked.merging(["all": .bool(true)]) { $1 })
        #expect(transport.downloads == ["F3"])
        #expect(answer.object["undetermined_file_ids"] as? [String] == ["F1", "F2"])
        #expect(!answer.raw.contains("private.png"))
        #expect(answer.complete == false)
        #expect(answer.note.contains("file_ids") && !answer.note.contains("include_direct_messages"), "\(answer.note)")
    }

    @Test("ids that differ only in letter case are not both used: Slack's have no small letters")
    func smallLetters() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport(["F1A", "F1a"].map { FilesFake.uploaded($0, channels: ["C01"]) },
                                       ["F1A": FilesTransport.body("abc"), "F1a": FilesTransport.body("xyz")])
        let answer = try await SaveFiles.run(transport, output)
        #expect(answer.status("F1A") == "saved")
        #expect(answer.status("F1a") == "failed")
        #expect(try output.read("T01/C01/files/a-F1A.png") == "abc")
        expectError(try await SaveFiles.result(transport, output, ["file_ids": .array([.string("F1a")])]), containing: ["file_ids"])
    }

    @Test("a files directory exchanged for a link while a file is fetched is not written through")
    func exchanged() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveLocationTests.make("elsewhere", in: output)
        let files = output.url.appendingPathComponent("T01/C01/files").path
        let elsewhere = output.url.appendingPathComponent("elsewhere").path
        let transport = HookedTransport(FilesTransport(["F1", "F2"].map { FilesFake.uploaded($0, channels: ["C01"]) },
                                                       ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("abc")])) { id in
            guard id == "F1" else { return }
            rename(files, files + ".old")
            symlink(elsewhere, files)
        }
        let answer = try await SaveFiles.run(transport, output)
        #expect(["F1", "F2"].map(answer.status) == ["failed", "failed"], "\(answer.raw)")
        #expect(answer.reason("F1").contains("symbolic link"))
        #expect(transport.inner.downloads == ["F1"])   // F2 was not even begun
        #expect(!output.listing().contains { $0.hasSuffix(".png") || $0.hasSuffix(".tmp") }, "\(output.listing())")
    }

    // spectra-scenario: slack-files / A slow download / the time of a call ends during it
    @Test("spec: a download still running when the call's time is over is ended, and its file is left, not failed")
    func slow() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let files = FilesTransport(["F1", "F2"].map { FilesFake.uploaded($0, channels: ["C01"]) },
                                   ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("abc")])
        let answer = try await SaveFiles.run(HalfTransport(files), output, limits: FileSaveLimits(seconds: 1))
        #expect(answer.stopped == "time_budget")
        #expect(answer.left == 2)
        #expect(answer.files.isEmpty)
        #expect(answer.note.contains("F1") && answer.note.contains("file_ids"), "\(answer.note)")
        #expect(output.listing().isEmpty)
        #expect(try await SaveFiles.run(files, output).complete == true)
    }
}

/// Runs `hook` with the file id before a download is answered.
struct HookedTransport: SlackTransport {
    let inner: FilesTransport
    let hook: @Sendable (String) -> Void
    init(_ inner: FilesTransport, hook: @escaping @Sendable (String) -> Void) {
        self.inner = inner
        self.hook = hook
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if request.httpMethod == "GET" { hook(String(request.url!.pathComponents[2].dropFirst("T01-".count))) }
        return try await inner.send(request)
    }
}
