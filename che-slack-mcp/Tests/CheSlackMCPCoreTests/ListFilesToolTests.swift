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

    /// A conversation with the flags Slack gives for every kind.
    static func conversation(_ id: String, im: Bool = false, mpim: Bool = false, isPrivate: Bool = false) -> String {
        #"{"id":"\#(id)","name":"n","is_im":\#(im),"is_mpim":\#(mpim),"is_private":\#(isPrivate)}"#
    }

    /// C01, C02 and C05 public, G01 private, G02 and C09 group direct
    /// messages, D01.
    static let conversations = #"{"ok":true,"channels":["#
        + [conversation("C01"), conversation("C02"), conversation("C05"), conversation("G01", isPrivate: true),
           conversation("G02", mpim: true), conversation("C09", mpim: true, isPrivate: true),
           conversation("D01", im: true)].joined(separator: ",") + "]}"

    /// `conversations.info`: C77 is a public channel the user has not
    /// joined, C78 an archived group direct message; the others are unknown.
    static func info(_ id: String?) -> String {
        switch id {
        case "C77": #"{"ok":true,"channel":\#(conversation("C77"))}"#
        case "C78": #"{"ok":true,"channel":\#(conversation("C78", mpim: true, isPrivate: true))}"#
        default: Fake.slackError("channel_not_found")
        }
    }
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
            case "conversations.info": return .body(FilesFake.info(call.parameters["channel"]))
            default: return .body(Fake.slackError("no_scripted_answer"))
            }
        }
    }

    @Test("include_direct_messages leaves nothing out and asks for no conversations")
    func included() async throws {
        let transport = Self.onePage(FilePlaceTests.places)
        let object = try Self.object(try await Self.call(transport, ["include_direct_messages": .bool(true)]))

        #expect(Self.ids(object).count == FilePlaceTests.places.count)
        #expect(object["direct_message_files_left_out"] == nil)
        #expect(transport.methods == ["files.list", "files.list"])
    }

    @Test("a named conversation is passed to Slack, and nothing is left out, also for a direct message")
    func oneConversation() async throws {
        let transport = Self.onePage([FilesFake.uploaded("F3", ims: ["D01"])])
        let object = try Self.object(try await Self.call(transport, ["conversation_id": .string("D01")]))

        #expect(Self.ids(object) == ["F3"])
        #expect(object["conversation_id"] as? String == "D01")
        #expect(transport.calls.map(\.parameters) == [["channel": "D01", "count": "100", "page": "1", "show_files_hidden_by_limit": "true"],
                                                      ["channel": "D01", "count": "100", "page": "2", "show_files_hidden_by_limit": "true"]])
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
            + #"],"has_more":false,"page":1,"undetermined_files_left_out":0}"#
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
