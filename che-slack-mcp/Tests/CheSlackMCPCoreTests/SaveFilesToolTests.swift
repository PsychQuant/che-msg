import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Saving files": what is saved, where, and what the
/// answer says.
@Suite("save_files", .timeLimit(.minutes(1)))
struct SaveFilesToolTests {
    // spectra-scenario: slack-files / What is saved / one file of each kind
    @Test("spec: uploaded files and canvases are saved, an external file only listed, a deleted one named as such")
    func kinds() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([
            FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.canvas("F2"),
            FilesFake.external("F3", url: "https://docs.example.com/d/1"), #"{"id":"F4","mode":"tombstone","channels":["C01"]}"#,
            FilesFake.uploaded("F5", ims: ["D01"]),
        ], ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("<h1>Plan</h1>", type: "text/html; charset=utf-8")])

        let answer = try await SaveFiles.run(transport, output)

        #expect(SaveFiles.saved(output) == ["T01/C01/files/Plan-F2.html", "T01/C01/files/a-F1.png"])
        #expect(try output.read("T01/C01/files/a-F1.png") == "abc")
        #expect(["F1", "F2", "F3", "F4", "F5"].map(answer.status) == ["saved", "saved", "link", "unavailable", nil])
        #expect(answer.path("F1") == "T01/C01/files/a-F1.png")
        #expect(answer.file("F1")["bytes"] as? Int == 3)
        #expect(answer.file("F3")["url"] as? String == "https://docs.example.com/d/1")
        #expect(answer.object["counts"] as? [String: Int]
                == ["saved": 2, "skipped": 0, "failed": 0, "links": 1, "unavailable": 1])
        #expect(answer.object["direct_message_files_left_out"] as? Int == 1)
        #expect(answer.object["output_dir"] as? String == output.path)
        #expect(answer.object["cannot_be_saved"] as? Int == 2)
        #expect(answer.complete == true)
        #expect(answer.note.contains("cannot save 2"), "\(answer.note)")
        #expect(answer.left == 0)
        #expect(answer.raw.hasPrefix("{" + noticeField + ","))
        #expect(transport.downloads == ["F1", "F2"])
    }

    @Test("directories are 0700 and files 0600, whatever the umask")
    func modes() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        _ = try await SaveFiles.run(FilesTransport([FilesFake.uploaded("F1", channels: ["C01"])],
                                                   ["F1": FilesTransport.body("abc")]), output)
        for directory in ["", "T01", "T01/C01", "T01/C01/files"] { #expect(try output.mode(directory) == 0o700, "\(directory)") }
        #expect(try output.mode("T01/C01/files/a-F1.png") == 0o600)
    }

    // spectra-scenario: slack-files / The directory of a file / shared in several conversations or none
    @Test("spec: one copy, under the first public channel by id, else private one, else direct message, whatever the field", arguments: [
        Shares(channels: ["C05", "C02"], groups: ["G01"], ims: ["D01"], directory: "C02"),
        Shares(groups: ["C09", "G01"], ims: ["D01"], directory: "G01"),
        Shares(channels: ["C09", "G01"], directory: "G01"),
        Shares(groups: ["C09", "C02"], directory: "C02"),
        Shares(channels: ["C77", "G01"], directory: "C77"),
        Shares(ims: ["D02", "D01"], directory: "D01"),
        Shares(groups: ["G98", "G02"], directory: "G02"),
        Shares(groups: ["G99", "G98"], directory: "G98"),
        Shares(directory: "no-conversation"),
        Shares(channels: ["../../x"], directory: "no-conversation"),
    ])
    func directory(shares: Shares) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let file = FilesFake.uploaded("F1", channels: shares.channels, groups: shares.groups, ims: shares.ims)
        _ = try await SaveFiles.run(FilesTransport([file], ["F1": FilesTransport.body("abc")]), output,
                                    ["all": .bool(true), "include_direct_messages": .bool(true)])
        #expect(SaveFiles.saved(output) == ["T01/\(shares.directory)/files/a-F1.png"])
    }

    @Test("when the kinds of its conversations cannot be asked for, a chosen file is saved under the first id")
    func kindsUnknown() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let error = Fake.slackError("missing_scope")
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C02"], ims: ["D01"])], ["F1": FilesTransport.body("abc")],
                                       bodies: ["users.conversations": error, "conversations.info": error])
        #expect(try await SaveFiles.run(transport, output, ["file_ids": .array([.string("F1")])]).path("F1")
                == "T01/C02/files/a-F1.png")
    }

    // spectra-scenario: slack-files / A file saved elsewhere / the copy is found by its id
    @Test("spec: a copy under another conversation, or under none, counts; the file is not saved twice", arguments: [
        ([String](), "no-conversation"), (["C05"], "C05"),
    ])
    func savedElsewhere(before: [String], directory: String) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: before)], ["F1": FilesTransport.body("abc")])
        let chosen: [String: Value] = ["file_ids": .array([.string("F1")])]
        _ = try await SaveFiles.run(transport, output, chosen)
        transport.list([FilesFake.uploaded("F1", channels: ["C01"])])

        for arguments in [chosen, ["all": .bool(true)]] {
            let answer = try await SaveFiles.run(transport, output, arguments)
            #expect(answer.status("F1") == "skipped")
            #expect(answer.path("F1") == "T01/\(directory)/files/a-F1.png")
        }
        #expect(transport.downloads == ["F1"])
    }

    @Test("a file Slack Connect shares without details is asked for once, then treated as what comes back")
    func fileAccess() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        func bare(_ id: String) -> String { #"{"id":"\#(id)","mode":"file_access","file_access":"check_file_info"}"# }
        let transport = FilesTransport([bare("F1"), bare("F2"), bare("F3")], ["F1": FilesTransport.body("abc")],
                                       details: ["F1": FilesFake.uploaded("F1", channels: ["C01"]),
                                                 "F2": FilesFake.uploaded("F2", ims: ["D01"])])
        let answer = try await SaveFiles.run(transport, output)
        #expect(answer.status("F1") == "saved")
        #expect(answer.object["direct_message_files_left_out"] as? Int == 1)
        #expect(answer.object["undetermined_file_ids"] as? [String] == ["F3"])
        #expect(transport.methods.filter { $0 == "files.info" }.count == 3)
    }

    @Test("a file of another kind, or hidden by the plan, cannot be saved and is counted; complete does not hide it")
    func cannotBeSaved() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([#"{"id":"F1","mode":"space","channels":["C01"]}"#,
                                        #"{"id":"F2","mode":"hidden_by_limit","channels":["C01"]}"#])
        let answer = try await SaveFiles.run(transport, output)
        #expect(["F1", "F2"].map(answer.status) == ["unavailable", "unavailable"])
        #expect(answer.reason("F2").contains("plan"))
        #expect(answer.object["cannot_be_saved"] as? Int == 2)
        #expect(answer.complete == true)
    }

    @Test("a file already saved stays where it is when it is shared in another conversation or renamed")
    func staysInPlace() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C05"])], ["F1": FilesTransport.body("abc")])
        _ = try await SaveFiles.run(transport, output)
        transport.list([FilesFake.uploaded("F1", name: "new.png", channels: ["C01", "C05"])])

        let answer = try await SaveFiles.run(transport, output)

        #expect(answer.status("F1") == "skipped")
        #expect(answer.path("F1") == "T01/C05/files/a-F1.png")
        #expect(SaveFiles.saved(output) == ["T01/C05/files/a-F1.png"])
        #expect(transport.downloads == ["F1"])
    }

    @Test("files of one name are all kept")
    func sameNames() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let files = [FilesFake.uploaded("F1", name: "image.png", channels: ["C01"]),
                     FilesFake.uploaded("F2", name: "IMAGE.png", channels: ["C01"]),
                     FilesFake.uploaded("F3", name: "image.png", channels: ["C01"])]
        _ = try await SaveFiles.run(FilesTransport(files, ["F1": FilesTransport.body("one"), "F2": FilesTransport.body("two"),
                                                           "F3": FilesTransport.body("thr")]), output)
        #expect(SaveFiles.saved(output).count == 3)
        #expect(try output.read("T01/C01/files/image-F3.png") == "thr")
    }

    @Test("chosen files are asked for one by one, a direct message's too; an unknown id fails alone")
    func chosen() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.uploaded("F5", ims: ["D01"])],
                                       ["F1": FilesTransport.body("abc"), "F5": FilesTransport.body("abc")])

        let answer = try await SaveFiles.run(transport, output,
                                             ["file_ids": .array([.string("F404"), .string("F5"), .string("F5")])])

        #expect(SaveFiles.saved(output) == ["T01/D01/files/a-F5.png"])
        #expect(answer.status("F404") == "failed")
        #expect(answer.reason("F404").contains("file_not_found"))
        #expect(answer.object["direct_message_files_left_out"] == nil)
        #expect(transport.methods == ["files.info", "files.info"])
    }

    @Test("the conversation filter is passed to Slack")
    func oneConversation() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = FilesTransport([FilesFake.uploaded("F5", ims: ["D01"])], ["F5": FilesTransport.body("abc")])
        let answer = try await SaveFiles.run(transport, output, ["all": .bool(true), "conversation_id": .string("D01")])
        #expect(answer.status("F5") == "saved")
        #expect(transport.methods == ["files.list", "files.list"])
    }

    @Test("a long answer keeps the counts, shows the failures first and says how many files it leaves out")
    func longAnswer() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let files = (1...6).map { FilesFake.uploaded("F\($0)", channels: ["C01"]) }
        let contents = Dictionary(uniqueKeysWithValues: (1...5).map { ("F\($0)", FilesTransport.body("abc")) })
        let answer = try await SaveFiles.run(FilesTransport(files, contents), output, limits: FileSaveLimits(shown: 2))
        #expect(answer.files.compactMap { $0["id"] as? String } == ["F6", "F1"])
        #expect(answer.object["files_not_shown"] as? Int == 4)
        #expect((answer.object["counts"] as? [String: Int])?["saved"] == 5)
    }

    @Test("arguments of another form are refused before the Keychain and Slack are asked", arguments: [
        ([:], "file_ids"), (["all": .bool(false)], "file_ids"),
        (["all": .bool(true), "file_ids": .array([.string("F1")])], "file_ids"),
        (["file_ids": .array([])], "file_ids"), (["file_ids": .string("F1")], "file_ids"),
        (["file_ids": .array([.string("../F1")])], "file_ids"),
        (["file_ids": .array([.string("F1")]), "conversation_id": .string("C01")], "conversation_id"),
        (["file_ids": .array([.string("F1")]), "include_direct_messages": .bool(true)], "include_direct_messages"),
        (["all": .string("yes")], "all"), (["all": .bool(true), "max_file_bytes": .int(0)], "max_file_bytes"),
        (["all": .bool(true), "output_dir": .string("files")], "output_dir"),
        (["all": .bool(true), "output_dir": .string("/tmp/.claude/x")], "output_dir"),
    ] as [([String: Value], String)])
    func refused(arguments: [String: Value], named: String) async throws {
        let transport = MethodTransport([:])
        let (handler, keychain) = try await readHandler(transport)
        let result = await handler.callTool(name: "save_files",
                                            arguments: ["output_dir": .string("/tmp/x")].merging(arguments) { $1 })
        expectRefused(result, naming: named, transport: transport, keychain: keychain)
    }
}

/// The conversations of a file, and the directory it belongs in.
struct Shares: Sendable {
    var channels: [String] = []
    var groups: [String] = []
    var ims: [String] = []
    let directory: String
}
