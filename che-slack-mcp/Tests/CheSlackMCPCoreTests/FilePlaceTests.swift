import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Direct messages in a file list": a file is listed
/// without `include_direct_messages` only when Slack says that one of its
/// conversations is a channel.
@Suite("place of a file", .timeLimit(.minutes(1)))
struct FilePlaceTests {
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
        FilesFake.uploaded("F10", channels: ["C78"]),
        FilesFake.uploaded("F11", channels: ["C79"]),
        FilesFake.uploaded("F12", channels: ["C80", "C01"]),
        FilesFake.uploaded("F13", ims: ["D99"]),
        FilesFake.uploaded("F14", channels: ["C79"], ims: ["D01"]),
    ]

    /// Page 1 holds `files`; `answers` go before the usual ones.
    static func transport(_ files: [String], _ answers: @escaping @Sendable (SlackCall) -> ScriptedAnswer? = { _ in nil })
        -> MethodTransport {
        MethodTransport { call in
            if let answer = answers(call) { return answer }
            switch call.method {
            case "files.list": return .body(FilesFake.list(call.parameters["page"] == "1" ? files : [],
                                                           page: Int(call.parameters["page"] ?? "") ?? 0))
            case "users.conversations": return .body(FilesFake.conversations)
            case "conversations.info": return .body(FilesFake.info(call.parameters["channel"]))
            default: return .body(Fake.slackError("no_scripted_answer"))
            }
        }
    }

    static func list(_ transport: MethodTransport) async throws -> [String: Any] {
        try ListFilesToolTests.object(try await ListFilesToolTests.call(transport))
    }

    static func asked(_ transport: MethodTransport) -> [String] {
        transport.calls.filter { $0.method == "conversations.info" }.compactMap { $0.parameters["channel"] }
    }

    // spectra-scenario: slack-files / Files of direct messages / which files the whole workspace has
    @Test("spec: only files with a known channel are listed; the others are counted, the undetermined ones with their ids")
    func directMessages() async throws {
        let transport = Self.transport(Self.places)
        let object = try await Self.list(transport)

        #expect(ListFilesToolTests.ids(object) == ["F1", "F2", "F6", "F9", "F12"])
        #expect(object["direct_message_files_left_out"] as? Int == 5)
        #expect(object["undetermined_files_left_out"] as? Int == 4)
        #expect(object["undetermined_file_ids"] as? [String] == ["F7", "F8", "F11", "F14"])
        let note = object["note"] as? String ?? ""
        #expect(note.contains("include_direct_messages") && note.contains("file_ids"), "\(note)")
        #expect(Self.asked(transport) == ["G99", "C77", "C78", "C79"], "each id once, none for a file in a known channel")
    }

    @Test("a conversation past the end of a shortened conversation list is asked for, not taken for a channel")
    func shortenedList() async throws {
        let transport = Self.transport([FilesFake.uploaded("F1", channels: ["C78"]), FilesFake.uploaded("F2", channels: ["C77"])]) {
            $0.method == "users.conversations"
                ? .body(#"{"ok":true,"channels":[],"response_metadata":{"next_cursor":"more"}}"#) : nil
        }
        let object = try await Self.list(transport)
        #expect(ListFilesToolTests.ids(object) == ["F2"])
        #expect(object["direct_message_files_left_out"] as? Int == 1)
    }

    @Test("an answer about a conversation that does not say what it is leaves the file out", arguments: [
        Fake.slackError("channel_not_found"), Fake.slackError("missing_scope"), "<html>", #"{"ok":true}"#,
        #"{"ok":true,"channel":{"id":"C77"}}"#, #"{"ok":true,"channel":{"id":"C77","is_im":false}}"#,
        #"{"ok":true,"channel":{"id":"C01","is_im":false,"is_mpim":false}}"#,
    ])
    func noAnswer(body: String) async throws {
        let object = try await Self.list(Self.transport([FilesFake.uploaded("F1", channels: ["C77"])]) {
            $0.method == "conversations.info" ? .body(body) : nil
        })
        #expect(ListFilesToolTests.ids(object).isEmpty)
        #expect(object["undetermined_file_ids"] as? [String] == ["F1"])
    }

    @Test("an entry of the conversation list without the flags of its kind is asked for as well")
    func listWithoutFlags() async throws {
        let transport = Self.transport([FilesFake.uploaded("F1", channels: ["C78"])]) {
            $0.method == "users.conversations" ? .body(#"{"ok":true,"channels":[{"id":"C78","name":"n"}]}"#) : nil
        }
        #expect(ListFilesToolTests.ids(try await Self.list(transport)).isEmpty)
        #expect(Self.asked(transport) == ["C78"])
    }

    @Test("when the conversation list, or the network under a question, fails, the call fails",
          arguments: ["users.conversations", "conversations.info"])
    func failure(method: String) async throws {
        let transport = Self.transport([FilesFake.uploaded("F1", channels: ["C77"])]) {
            guard $0.method == method else { return nil }
            return method == "users.conversations" ? .body(Fake.slackError("missing_scope")) : .fail(URLError(.timedOut))
        }
        let result = try await ListFilesToolTests.call(transport)
        #expect(result.isError == true)
        #expect(!text(result).contains("F1"))
    }

    @Test("past the limit of questions a file is left out with its id")
    func bound() async throws {
        let count = FilePlaces.maxQuestions + 2
        let files = (1...count).map { FilesFake.uploaded("F\($0)", channels: ["C\(1000 + $0)"]) }
        let transport = Self.transport(files) { call in
            call.method == "conversations.info"
                ? .body(#"{"ok":true,"channel":\#(FilesFake.conversation(call.parameters["channel"] ?? ""))}"#) : nil
        }
        let object = try await Self.list(transport)
        #expect(Self.asked(transport).count == FilePlaces.maxQuestions)
        #expect(ListFilesToolTests.ids(object).count == FilePlaces.maxQuestions)
        #expect(object["undetermined_file_ids"] as? [String] == ["F\(count - 1)", "F\(count)"])
    }

    @Test("save_files with all saves none of them and says so; by file_ids they are saved")
    func saving() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let contents = Dictionary(uniqueKeysWithValues: (1...14).map { ("F\($0)", FilesTransport.body("abc")) })
        let transport = FilesTransport(Self.places, contents)

        let all = try await SaveFiles.run(transport, output)
        #expect(Set(transport.downloads) == ["F1", "F2", "F6", "F9", "F12"])
        #expect(all.object["direct_message_files_left_out"] as? Int == 5)
        #expect(all.object["undetermined_file_ids"] as? [String] == ["F7", "F8", "F11", "F14"])
        #expect(all.note.contains("file_ids"))
        #expect(all.complete == false)

        let chosen = try await SaveFiles.run(transport, output, ["file_ids": .array(["F7", "F8", "F10"].map(Value.string))])
        #expect(["F7", "F8", "F10"].map(chosen.status) == ["saved", "saved", "saved"])
        #expect(chosen.object["undetermined_files_left_out"] == nil)
        #expect(chosen.complete == true)
    }

    /// Deleted or hidden files with a name, in a channel, in a direct
    /// message, somewhere unknown and nowhere.
    static let gone = [
        #"{"id":"F1","name":"n1","title":"t1","user":"U02","mode":"tombstone","channels":["C01"]}"#,
        #"{"id":"F2","name":"n2","title":"t2","user":"U02","mode":"tombstone","ims":["D01"]}"#,
        #"{"id":"F3","name":"n3","title":"t3","user":"U02","mode":"hidden_by_limit","groups":["G99"]}"#,
        #"{"id":"F4","name":"n4","title":"t4","user":"U02","mode":"hosted","is_hidden_by_limit":1}"#,
    ]

    // spectra-scenario: slack-files / Files that are gone / what is said of them
    @Test("spec: a deleted or hidden file is listed wherever it was, with its facts only when that is a known channel",
          arguments: [nil, "C01"])
    func gone(conversation: String?) async throws {
        let filter: [String: Value] = conversation.map { ["conversation_id": .string($0)] } ?? [:]
        let transport = ListFilesToolTests.onePage(Self.gone)
        let object = try ListFilesToolTests.object(try await ListFilesToolTests.call(transport, filter))
        #expect(ListFilesToolTests.ids(object) == ["F1", "F2", "F3", "F4"])
        let files = try #require(object["files"] as? [[String: Any]])
        #expect(files.map { $0["name"] as? String } == ["n1", nil, nil, nil])
        #expect(files.map { $0["kind"] as? String } == ["deleted", "deleted", "hidden", "hidden"])
        for file in files.dropFirst() { #expect(Set(file.keys) == ["id", "kind", "mode", "conversation_ids"]) }
        #expect(files.dropFirst().allSatisfy { ($0["conversation_ids"] as? [String])?.isEmpty == true })
        #expect(object["undetermined_files_left_out"] as? Int == 0)
        #expect(!transport.methods.contains("conversations.info"))

        let output = TemporaryDirectory()
        defer { output.remove() }
        let answer = try await SaveFiles.run(FilesTransport(Self.gone), output, filter.merging(["all": .bool(true)]) { $1 })
        #expect(answer.object["cannot_be_saved"] as? Int == 4)
        #expect(answer.complete == true, "\(answer.raw)")
        #expect(!answer.note.contains("file_ids"))
        for hidden in ["n2", "t2", "n3", "t3", "n4", "t4"] { #expect(!answer.raw.contains("\"\(hidden)\"")) }
    }

    @Test("with include_direct_messages a deleted file has its facts wherever it was")
    func goneIncluded() async throws {
        let object = try ListFilesToolTests.object(try await ListFilesToolTests.call(
            ListFilesToolTests.onePage(Self.gone), ["include_direct_messages": .bool(true)]))
        #expect((object["files"] as? [[String: Any]])?.map { $0["name"] as? String } == ["n1", "n2", "n3", "n4"])
    }
}
