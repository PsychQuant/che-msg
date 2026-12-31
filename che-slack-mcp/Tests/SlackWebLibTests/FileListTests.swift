import Foundation
import Testing
@testable import SlackWebLib

/// spec: slack-web-client, "File listing".
@Suite("files.list and files.info")
struct FileListTests {
    let credential = SlackCredential(teamID: "T01", token: "xoxc-1", cookie: "xoxd-1")

    static func file(_ json: String) throws -> SlackListedFile {
        try JSONDecoder().decode(SlackListedFile.self, from: Data(json.utf8))
    }

    static func page(_ ids: [String], page: Int? = nil, pages: Int? = nil) -> SlackFilePage {
        SlackFilePage(files: ids.map { SlackListedFile(id: $0) }, page: page, pages: pages)
    }

    @Test("a page is asked for with count and page, and the channel only when given")
    func parameters() async throws {
        let body = #"{"ok":true,"files":[{"id":"F1","name":"a.png"}],"paging":{"count":100,"total":591,"page":2,"pages":3}}"#
        let transport = RecordingTransport([.respond(status: 200, body: body)])
        let client = SlackWebClient(transport: transport, clock: VirtualClock())

        let page = try await client.filesList(channel: nil, page: 2, count: 100, credential: credential)
        _ = try await client.filesList(channel: "C01", page: 1, count: 100, credential: credential)

        #expect(page.files.map(\.id) == ["F1"])
        #expect(page.page == 2)
        #expect(page.pages == 3)
        let bodies = await transport.requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        #expect(bodies == ["token=xoxc-1&count=100&page=2&show_files_hidden_by_limit=true",
                           "token=xoxc-1&channel=C01&count=100&page=1&show_files_hidden_by_limit=true"])
    }

    @Test("files.info answers one file")
    func info() async throws {
        let transport = RecordingTransport([.respond(status: 200, body: #"{"ok":true,"file":{"id":"F1","size":3},"comments":[]}"#)])
        let client = SlackWebClient(transport: transport, clock: VirtualClock())

        let file = try await client.fileInfo(id: "F1", credential: credential)

        #expect(file == SlackListedFile(id: "F1", size: 3))
        #expect(await transport.requests.first?.url?.lastPathComponent == "files.info")
    }

    // spectra-scenario: slack-web-client / Kinds of files / what makes a kind
    @Test("spec: the kind of a file", arguments: [
        (#"{"id":"F1","mode":"hosted","filetype":"png"}"#, SlackListedFile.Kind.uploaded),
        (#"{"id":"F1","mode":"snippet","filetype":"text"}"#, .uploaded),
        (#"{"id":"F1","mode":"quip","filetype":"quip"}"#, .canvas),
        (#"{"id":"F1","mode":"hosted","filetype":"quip"}"#, .canvas),
        (#"{"id":"F1","mode":"hosted","mimetype":"application/vnd.slack-docs"}"#, .canvas),
        (#"{"id":"F1","mode":"external","filetype":"gdoc","is_external":true}"#, .external),
        (#"{"id":"F1","mode":"tombstone"}"#, .deleted),
        (#"{"id":"F1","mode":"hidden_by_limit"}"#, .hidden),
        (#"{"id":"F1","mode":"hosted","is_hidden_by_limit":1}"#, .hidden),
        (#"{"id":"F1","mode":"hosted","is_hidden_by_limit":0}"#, .uploaded),
        (#"{"id":"F1","mode":"post"}"#, .other),
        (#"{"id":"F1"}"#, .other),
    ])
    func kinds(json: String, kind: SlackListedFile.Kind) throws {
        #expect(try Self.file(json).kind == kind)
    }

    @Test("a field of an unexpected type counts as absent; a file without an id does not decode")
    func lenient() throws {
        let file = try Self.file(#"{"id":"F1","size":"big","channels":null,"groups":["G1"],"created":1.5,"is_external":0}"#)
        #expect(file == SlackListedFile(id: "F1", groups: ["G1"]))
        #expect(throws: (any Error).self) { try Self.file(#"{"name":"a"}"#) }
    }

    // spectra-scenario: slack-web-client / The end of a file list / pages and what is asked for next
    @Test("spec: only what Slack returned decides the end; paging.pages can only make the walk longer")
    func walk() {
        var plain = SlackFileWalk(from: 1)
        #expect(plain.take(Self.page(["F1", "F2"], page: 1, pages: 1)).map(\.id) == ["F1", "F2"])
        #expect(plain.nextPage == 2)   // a page with files asks for the next, whatever `pages` says
        #expect(plain.take(Self.page([], page: 2, pages: 1)).isEmpty)
        #expect(plain.nextPage == nil)

        // The measured workspace: files on page 1 only, although Slack counts 3 pages.
        var measured = SlackFileWalk(from: 1)
        _ = measured.take(Self.page(["F1"], page: 1, pages: 3))
        _ = measured.take(Self.page([], page: 2, pages: 3))
        #expect(measured.nextPage == 3)   // files the user cannot see can empty a page in the middle
        #expect(measured.take(Self.page(["F2"], page: 3, pages: 3)).map(\.id) == ["F2"])
        _ = measured.take(Self.page([], page: 4, pages: 3))
        #expect(measured.nextPage == nil)

        // Without a page count an empty page is the end.
        var silent = SlackFileWalk(from: 5)
        _ = silent.take(Self.page([]))
        #expect(silent.nextPage == nil)
    }

    @Test("a file seen before is left out, a last page with nothing new or another page than asked for is the end")
    func repeats() {
        var shifted = SlackFileWalk(from: 1)
        _ = shifted.take(Self.page(["F3", "F2"]))
        #expect(shifted.take(Self.page(["F2", "F1"])).map(\.id) == ["F1"])
        #expect(shifted.nextPage == 3)
        #expect(shifted.take(Self.page(["F2", "F1"])).isEmpty)
        #expect(shifted.nextPage == nil)

        // Slack counts a page after the one that brought nothing new.
        var repeated = SlackFileWalk(from: 1)
        _ = repeated.take(Self.page(["F1", "F2"], page: 1, pages: 3))
        #expect(repeated.take(Self.page(["F2"], page: 2, pages: 3)).isEmpty)
        #expect(repeated.nextPage == 3)
        #expect(repeated.take(Self.page(["F3"], page: 3, pages: 3)).map(\.id) == ["F3"])
        #expect(repeated.take(Self.page(["F3"], page: 4, pages: 3)).isEmpty)
        #expect(repeated.nextPage == nil)

        var clamped = SlackFileWalk(from: 7)
        #expect(clamped.take(Self.page(["F1"], page: 1, pages: 1)).isEmpty)
        #expect(clamped.nextPage == nil)
    }
}
