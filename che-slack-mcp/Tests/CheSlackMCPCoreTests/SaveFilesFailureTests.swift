import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Downloads that are not the file".
@Suite("save_files failures", .timeLimit(.minutes(1)))
struct SaveFilesFailureTests {
    static let html = "text/html; charset=utf-8"
    static let signIn = #"<!DOCTYPE html><html><head><title>Sign in | Slack</title></head><body><form method="post" action="/signin"></form></body></html>"#

    /// F1 is what the test is about, F2 a file that works.
    static func transport(_ first: String, _ answer: ScriptedAnswer) -> FilesTransport {
        FilesTransport([first, FilesFake.uploaded("F2", channels: ["C01"])], ["F1": answer, "F2": FilesTransport.body("abc")])
    }

    // spectra-scenario: slack-files / An answer that is not the file / what is not saved
    @Test("spec: such an answer is not saved, leaves nothing behind and does not stop the others", arguments: [
        (FilesFake.uploaded("F1", channels: ["C01"]), FilesTransport.body(signIn, type: html), "web page", true),
        (FilesFake.uploaded("F1", name: "a.html", channels: ["C01"], filetype: "html"),
         FilesTransport.body(signIn, type: html), "bytes", true),
        (FilesFake.canvas("F1"), FilesTransport.body(signIn, type: html), "sign-in page", true),
        (FilesFake.uploaded("F1", channels: ["C01"]), FilesTransport.body("ab"), "2 bytes", true),
        (FilesFake.uploaded("F1", channels: ["C01"]), .response(status: 302, headers: ["Location": "https://x.slack.com/"], body: ""),
         "redirect (HTTP 302)", true),
        (FilesFake.uploaded("F1", channels: ["C01"]), .response(status: 403, headers: [:], body: "no"), "HTTP 403", true),
        (FilesFake.uploaded("F1", channels: ["C01"]), .response(status: 404, headers: [:], body: "no"), "HTTP 404", false),
        (FilesFake.uploaded("F1", channels: ["C01"]), .fail(EchoingTransportError(text: "lost Bearer \(Fake.alphaToken)")), "lost", false),
    ])
    func notTheFile(file: String, answer: ScriptedAnswer, reason: String, sessionChecked: Bool) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = Self.transport(file, answer)

        let saved = try await SaveFiles.run(transport, output)

        #expect(saved.status("F1") == "failed")
        #expect(saved.reason("F1").contains(reason), "\(saved.reason("F1"))")
        #expect(saved.status("F2") == "saved")
        #expect(SaveFiles.saved(output) == ["T01/C01/files/a-F2.png"])
        #expect(transport.methods.contains("auth.test") == sessionChecked)
    }

    @Test("a canvas is saved whatever its text says; one with a form or a script only while the session is valid", arguments: [
        (#"<h1>How to sign in</h1><p>Use &lt;form&gt; at <a href="https://slack.com/signin">signin</a></p>"#, false),
        ("<script>render()</script><h1>Designing the blog in July: sign in, login</h1>", true),
        (#"<form action="/designing"><input type="checkbox"></form><p>login</p>"#, true),
    ])
    func canvasText(text: String, sessionChecked: Bool) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = Self.transport(FilesFake.canvas("F1"), FilesTransport.body(text, type: Self.html))
        #expect(try await SaveFiles.run(transport, output).status("F1") == "saved")
        #expect(transport.methods.contains("auth.test") == sessionChecked)

        let again = TemporaryDirectory()
        defer { again.remove() }
        transport.set(method: "auth.test", Fake.slackError("some_error"))
        #expect(try await SaveFiles.run(transport, again).status("F1") == (sessionChecked ? "failed" : "saved"))
    }

    @Test("signs of a sign-in page are tags, not words", arguments: [
        (#"<input name="p" type="password">"#, true), ("<INPUT TYPE=password>", true),
        (#"<form action="https://x.slack.com/sso/saml/start">"#, true), ("<form method=post action='/sign-in?x=1'>", true),
        (#"<form action="/assigning/login-help">"#, false), (#"<input type="text" value="password">"#, false),
        (#"<form><p>sign in</p>"#, false), ("password signin login", false),
        ("<input\ntype = 'password'/>", true), ("<input type=password", true), (#"<input type="passwords">"#, false),
        (#"<p <form x action = "/a?next=login">"#, true), (#"<form action="/a" action="/login">"#, true),
        (#"<form data-action="/login">"#, false), (#"<form></form><a action="/login">"#, false),
        (#"<forms action="/login">"#, false), ("<form action=", false), ("", false),
    ])
    func signInPages(html: String, expected: Bool) {
        #expect(FileDownload.isSignInPage(Data(html.utf8)) == expected)
    }

    @Test("a page is read once, however its tags are written", arguments: [
        "<form ", "<input ", "<form action", "<form action ", "<input type=", "<form action=/", " action=", "<", "<form\u{301}",
    ])
    func readOnce(piece: String) {
        // Reading on to the end from each tag took minutes for this size.
        let size = 256 * 1024
        for page in [String(repeating: piece, count: size / piece.utf8.count), piece + String(repeating: " ", count: size)] {
            var isSignIn = true
            let time = ContinuousClock().measure { isSignIn = FileDownload.isSignInPage(Data(page.utf8)) }
            #expect(!isSignIn)
            #expect(time < .seconds(20))
        }
    }

    @Test("an HTML file that was uploaded is saved when its size is right")
    func uploadedHTML() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let file = FilesFake.uploaded("F1", name: "a.html", channels: ["C01"], filetype: "html")
        let answer = try await SaveFiles.run(Self.transport(file, FilesTransport.body("<b>", type: Self.html)), output)
        #expect(answer.status("F1") == "saved")
    }

    // spectra-scenario: slack-files / A session that ended / during the downloads
    @Test("spec: a session that ended stops the call with the usual error, and what was saved stays")
    func sessionEnded() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport(["F1", "F2", "F3"].map { FilesFake.uploaded($0, channels: ["C01"]) },
                                       ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body(Self.signIn, type: Self.html),
                                        "F3": FilesTransport.body("abc")],
                                       bodies: ["auth.test": Fake.slackError("invalid_auth")])

        let result = try await SaveFiles.result(transport, output)

        expectError(result, containing: ["T01 alpha", "no longer valid", "slack-all auth import", "1 file"])
        #expect(SaveFiles.saved(output) == ["T01/C01/files/a-F1.png"])
        #expect(transport.downloads == ["F1", "F2"])
    }

    @Test("a file over max_file_bytes is not asked for; a canvas is cut off there")
    func tooLarge() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", size: 11, channels: ["C01"]), FilesFake.canvas("F2")],
                                       ["F2": FilesTransport.body("12345678901", type: "text/plain")])
        let answer = try await SaveFiles.run(transport, output, ["all": .bool(true), "max_file_bytes": .int(10)])
        for id in ["F1", "F2"] {
            #expect(answer.status(id) == "failed")
            #expect(answer.reason(id).contains("max_file_bytes"))
        }
        #expect(transport.downloads == ["F2"])
        #expect(output.listing().isEmpty)
    }

    @Test("an address elsewhere gets no request, and is not repeated")
    func otherHost() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let file = #"{"id":"F1","mode":"hosted","name":"a","size":3,"channels":["C01"],"url_private_download":"https://files.slack.com.example.com/a"}"#
        let transport = FilesTransport([file])
        let answer = try await SaveFiles.run(transport, output)
        #expect(answer.status("F1") == "failed")
        #expect(answer.reason("F1").contains("files.slack.com"))
        #expect(!answer.raw.contains("example.com"))
        #expect(transport.downloads.isEmpty)
    }

    @Test("a file id that is no id is not used in a path")
    func oddID() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("../../F1", channels: ["C01"])])
        let answer = try await SaveFiles.run(transport, output)
        #expect((answer.object["counts"] as? [String: Int])?["failed"] == 1)
        #expect(transport.downloads.isEmpty)
        #expect(output.listing().isEmpty)
    }

    @Test("a cancelled download leaves neither the file nor its beginning")
    func cancelled() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = HalfTransport(FilesTransport([FilesFake.uploaded("F1", channels: ["C01"])]))
        let call = Task { try await SaveFiles.result(transport, output) }
        try await transport.half.pass()
        #expect(SaveFiles.saved(output).count == 1)   // the temporary file

        call.cancel()
        let result = try await call.value

        expectError(result, containing: ["cancelled"])
        #expect(output.listing().isEmpty)
    }
}

/// Sends the first piece of a download, then nothing until cancelled.
final class HalfTransport: SlackTransport, @unchecked Sendable {
    let inner: FilesTransport
    /// Opens once the first piece was taken and the next asked for.
    let half = Gate()
    private let never = Gate()
    init(_ inner: FilesTransport) { self.inner = inner }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { try await inner.send(request) }

    func open(_ request: URLRequest) async throws -> SlackStreamedAnswer {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        nonisolated(unsafe) var sent = false
        return SlackStreamedAnswer(response: response, pieces: AsyncThrowingStream {
            if !sent {
                sent = true
                return Data("ab".utf8)
            }
            self.half.open()
            try await self.never.pass()
            return nil
        })
    }
}
