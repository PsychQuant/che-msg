import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// `files.list`, `files.info` and `users.conversations` bodies.
enum FilesFake {
    static func list(_ files: [String], page: Int = 1, pages: Int = 1) -> String {
        #"{"ok":true,"files":[\#(files.joined(separator: ","))],"paging":{"count":100,"total":591,"page":\#(page),"pages":\#(pages)}}"#
    }

    /// An uploaded file with its private addresses.
    static func uploaded(_ id: String, name: String = "a.png", size: Int = 3, channels: [String] = [],
                         groups: [String] = [], ims: [String] = [], filetype: String = "png") -> String {
        func array(_ ids: [String]) -> String { "[" + ids.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
        return #"{"id":"\#(id)","name":"\#(name)","title":"T \#(name)","mode":"hosted","filetype":"\#(filetype)","#
            + #""size":\#(size),"created":1793498700,"user":"U02","channels":\#(array(channels)),"groups":\#(array(groups)),"#
            + #""ims":\#(array(ims)),"url_private":"\#(privateURL(id))","url_private_download":"\#(downloadURL(id))"}"#
    }

    static func canvas(_ id: String, title: String = "Plan", channels: [String] = ["C01"]) -> String {
        #"{"id":"\#(id)","name":"\#(title)","title":"\#(title)","mode":"quip","filetype":"quip","size":99,"#
            + #""channels":\#(channels),"url_private":"\#(privateURL(id))","url_private_download":"\#(downloadURL(id))"}"#
    }

    static func external(_ id: String, url: String, channels: [String] = ["C01"]) -> String {
        #"{"id":"\#(id)","name":"Sheet","title":"Sheet","mode":"external","is_external":true,"external_url":"\#(url)","#
            + #""url_private":"\#(url)","channels":\#(channels)}"#
    }

    static func privateURL(_ id: String) -> String { "https://files.slack.com/files-pri/T01-\(id)/f" }
    static func downloadURL(_ id: String) -> String { "https://files.slack.com/files-pri/T01-\(id)/download/f" }

    /// C01 public, G01 private, G02 and C09 group direct messages, D01.
    static let conversations = #"{"ok":true,"channels":[{"id":"C01","name":"general"},{"id":"G01","is_private":true},"#
        + #"{"id":"G02","is_mpim":true},{"id":"C09","is_mpim":true,"is_private":true},{"id":"D01","is_im":true}]}"#
}

/// spec: slack-files, "Listing files".
@Suite("list_files", .timeLimit(.minutes(1)))
struct ListFilesToolTests {
    static func call(_ transport: MethodTransport, _ arguments: [String: Value] = [:]) async throws -> CallTool.Result {
        let (handler, _) = try await readHandler(transport)
        return await handler.callTool(name: "list_files", arguments: arguments)
    }

    static func object(_ result: CallTool.Result) throws -> [String: Any] {
        try #require(result.isError == false, "\(text(result))")
        expectNoSecrets(result)
        return try #require(try json(result) as? [String: Any])
    }

    static func ids(_ object: [String: Any]) -> [String] {
        (object["files"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }

    /// Page 1 holds `files`, page 2 nothing.
    static func onePage(_ files: [String]) -> MethodTransport {
        MethodTransport { call in
            switch call.method {
            case "files.list": return .body(FilesFake.list(call.parameters["page"] == "1" ? files : [],
                                                           page: Int(call.parameters["page"] ?? "") ?? 0))
            case "users.conversations": return .body(FilesFake.conversations)
            default: return .body(Fake.slackError("no_scripted_answer"))
            }
        }
    }

    static let places = [
        FilesFake.uploaded("F1", channels: ["C01"]),
        FilesFake.uploaded("F2", groups: ["G01"]),
        FilesFake.uploaded("F3", ims: ["D01"]),
        FilesFake.uploaded("F4", groups: ["G02"]),
        FilesFake.uploaded("F5", channels: ["C09"]),
        FilesFake.uploaded("F6", channels: ["C01"], ims: ["D01"]),
        FilesFake.uploaded("F7", groups: ["G99"]),
        FilesFake.uploaded("F8"),
        FilesFake.uploaded("F9", channels: ["C77"]),
    ]

    // spectra-scenario: slack-files / Files of direct messages / which files the whole workspace has
    @Test("spec: files shared only in direct messages are left out and counted; one whose place is unknown stays, marked")
    func directMessages() async throws {
        let object = try Self.object(try await Self.call(Self.onePage(Self.places)))

        #expect(Self.ids(object) == ["F1", "F2", "F6", "F7", "F8", "F9"])
        #expect(object["direct_message_files_left_out"] as? Int == 3)
        let files = try #require(object["files"] as? [[String: Any]])
        #expect(files.filter { $0["place_unknown"] as? Bool == true }.compactMap { $0["id"] as? String } == ["F7", "F8"])
        #expect(files[2]["conversation_ids"] as? [String] == ["C01", "D01"])
    }

    @Test("include_direct_messages leaves nothing out and asks for no conversations")
    func included() async throws {
        let transport = Self.onePage(Self.places)
        let object = try Self.object(try await Self.call(transport, ["include_direct_messages": .bool(true)]))

        #expect(Self.ids(object).count == Self.places.count)
        #expect(object["direct_message_files_left_out"] == nil)
        #expect(transport.methods == ["files.list", "files.list"])
    }

    @Test("a named conversation is passed to Slack, and nothing is left out, also for a direct message")
    func oneConversation() async throws {
        let transport = Self.onePage([FilesFake.uploaded("F3", ims: ["D01"])])
        let object = try Self.object(try await Self.call(transport, ["conversation_id": .string("D01")]))

        #expect(Self.ids(object) == ["F3"])
        #expect(object["conversation_id"] as? String == "D01")
        #expect(transport.calls.map(\.parameters) == [["channel": "D01", "count": "100", "page": "1"],
                                                      ["channel": "D01", "count": "100", "page": "2"]])
    }

    // spectra-scenario: slack-files / An entry of the list / what is returned for each kind
    @Test("spec: an entry has the file's facts and, for an external file only, its address; never a private address")
    func entries() async throws {
        let result = try await Self.call(Self.onePage([
            FilesFake.uploaded("F1", channels: ["C01"]),
            FilesFake.external("F2", url: "https://docs.example.com/d/1?x=2"),
            #"{"id":"F3","mode":"tombstone","channels":["C01"]}"#,
            FilesFake.canvas("F4"),
        ]))

        let expected = #"{\#(noticeField),"direct_message_files_left_out":0,"files":["#
            + #"{"conversation_ids":["C01"],"created":"2026-11-01T02:05:00Z","id":"F1","kind":"uploaded","mode":"hosted","name":"a.png","size":3,"title":"T a.png","type":"png","user_id":"U02"},"#
            + #"{"conversation_ids":["C01"],"id":"F2","kind":"external","mode":"external","name":"Sheet","title":"Sheet","url":"https://docs.example.com/d/1?x=2"},"#
            + #"{"conversation_ids":["C01"],"id":"F3","kind":"deleted","mode":"tombstone"},"#
            + #"{"conversation_ids":["C01"],"id":"F4","kind":"canvas","mode":"quip","name":"Plan","size":99,"title":"Plan","type":"quip"}"#
            + #"],"has_more":false,"page":1}"#
        expectJSON(result, expected)
    }

    @Test("the address of an external file is left out when it is a Slack address, no web address or holds a password",
          arguments: ["https://files.slack.com/files-pri/T01-F1/a?t=xoxe-1", "https://slack.com/x",
                      "https://me:pw@docs.example.com/", "file:///etc/hosts", "javascript:alert(1)"])
    func hiddenAddresses(url: String) async throws {
        let result = try await Self.call(Self.onePage([FilesFake.external("F1", url: url)]))
        let object = try Self.object(result)
        #expect(Self.ids(object) == ["F1"])
        #expect((object["files"] as? [[String: Any]])?.first?["url"] == nil)
        #expect(!text(result).contains(url))
    }

    // spectra-scenario: slack-files / Pages of the list / when more is said to come
    @Test("spec: a page with enough files ends the call with next_page; the end needs an empty page")
    func pages() async throws {
        let full = (1...100).map { FilesFake.uploaded("F\($0)", channels: ["C01"]) }
        let transport = MethodTransport { call in
            guard call.method == "files.list" else { return .body(FilesFake.conversations) }
            let page = Int(call.parameters["page"] ?? "") ?? 0
            return .body(FilesFake.list(page == 1 ? full : page == 3 ? [FilesFake.uploaded("F900", channels: ["C01"])] : [],
                                        page: page, pages: 3))
        }

        let first = try Self.object(try await Self.call(transport))
        #expect(Self.ids(first).count == 100)
        #expect(first["has_more"] as? Bool == true)
        #expect(first["next_page"] as? Int == 2)
        #expect(transport.methods.filter { $0 == "files.list" }.count == 1)

        // Page 2 is empty although page 3 is not.
        let second = try Self.object(try await Self.call(transport, ["page": .int(2)]))
        #expect(Self.ids(second) == ["F900"])
        #expect(second["has_more"] as? Bool == false)
        #expect(second["next_page"] == nil)
    }

    @Test("a call reads at most its number of pages, and then says where to go on")
    func bounded() async throws {
        let transport = MethodTransport { call in
            guard call.method == "files.list" else { return .body(FilesFake.conversations) }
            let page = Int(call.parameters["page"] ?? "") ?? 0
            return .body(FilesFake.list([FilesFake.uploaded("F\(page)", ims: ["D01"])], page: page, pages: 1))
        }
        let object = try Self.object(try await Self.call(transport))

        #expect(transport.methods.filter { $0 == "files.list" }.count == SlackToolHandler.listFilesMaxPages)
        #expect(object["next_page"] as? Int == SlackToolHandler.listFilesMaxPages + 1)
        #expect(object["has_more"] as? Bool == true)
        #expect(object["direct_message_files_left_out"] as? Int == SlackToolHandler.listFilesMaxPages)
    }

    @Test("an argument of another form is refused before the Keychain and Slack are asked",
          arguments: [("conversation_id", Value.string("#general")), ("conversation_id", .int(1)),
                      ("include_direct_messages", .string("true")), ("include_direct_messages", .int(1)),
                      ("page", .int(0)), ("page", .string("2"))])
    func refused(argument: String, value: Value) async throws {
        let transport = MethodTransport([:])
        let (handler, keychain) = try await readHandler(transport)
        let result = await handler.callTool(name: "list_files", arguments: [argument: value])
        expectRefused(result, naming: argument, transport: transport, keychain: keychain)
    }

    @Test("an invalid session is the usual error")
    func invalidSession() async throws {
        let result = try await Self.call(MethodTransport(["files.list": Fake.slackError("invalid_auth")]))
        expectError(result, containing: ["T01 alpha", "no longer valid", "slack-all auth import"])
    }
}
