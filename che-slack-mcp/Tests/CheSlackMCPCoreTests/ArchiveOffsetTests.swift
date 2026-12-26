import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Slack archive tool parameters": the offset a
/// call without `utc_offset` uses. The server is at +02:00 in summer and at
/// +01:00 from 2026-10-25 on. `1792497600` is 2026-10-20 14:00 at +02:00;
/// `1793658600` is 2026-11-03 00:30 at +02:00 and 2026-11-02 23:30 at +01:00.
@Suite("archive_conversation_to_markdown default utc_offset")
struct ArchiveOffsetTests {
    static let summer = 2 * 3600
    static let winter = 3600
    static let winterRun = 1_793_662_200
    static let october = #"{"user":"U02","text":"october","ts":"1792497600.000100"}"#
    static let november = #"{"user":"U02","text":"november","ts":"1793658600.000100"}"#

    static func handler(_ transport: MethodTransport, offset: Int, pages: Int = 50) async throws -> SlackToolHandler {
        var handler = ArchiveRangeTests.at(winterRun, pages: pages, try await readHandler(transport).0)
        handler.localOffsetSeconds = { offset }
        return handler
    }

    /// One call without `utc_offset` against a history of `messages`.
    static func archive(_ messages: [String], offset: Int, into output: TemporaryDirectory,
                        _ extra: [String: Value] = [:]) async throws -> (result: CallTool.Result, slack: MethodTransport) {
        let slack = ArchiveToolTests.slack(history: ArchiveFake.history(messages))
        let result = await ArchiveToolTests.archive(try await handler(slack, offset: offset), into: output, extra)
        return (result, slack)
    }

    /// Writes `T01/C01/<day>.md` with `offset` in its frontmatter (no
    /// `utc_offset` line for nil).
    static func preset(_ day: String, offset: String?, in output: TemporaryDirectory) throws {
        let file = output.url.appendingPathComponent("T01/C01/\(day).md")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let line = offset.map { "utc_offset: \"\($0)\"\n" } ?? ""
        try "---\nteam_id: \"T01\"\nconversation_id: \"C01\"\ndate: \(day)\n\(line)---\n\n"
            .write(to: file, atomically: false, encoding: .utf8)
    }

    // spectra-scenario: slack-chat-archive / The clock changes after the first archive / archived in summer, called again in winter
    @Test("spec: an archive started at +02:00 continues at +02:00 when the server is at +01:00")
    func clockChange() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let first = try await Self.archive([Self.october], offset: Self.summer, into: output)
        #expect(text(first.result).contains(#""utc_offset":"+02:00""#), "\(text(first.result))")

        let second = try await Self.archive([Self.november, Self.october], offset: Self.winter, into: output)

        #expect(second.result.isError == false, "\(text(second.result))")
        #expect(text(second.result).contains(#""files":["T01/C01/2026-11-03.md"]"#))
        #expect(text(second.result).contains(#""utc_offset":"+02:00""#))
        let file = try output.read("T01/C01/2026-11-03.md")
        #expect(file.contains("utc_offset: \"+02:00\"\n"))
        #expect(file.contains("**00:30 Alex**：\nnovember\n"))
    }

    // spectra-scenario: slack-chat-archive / The clock changes after the first archive / which offset a call uses
    @Test("spec: the given utc_offset, else the one the day files record, else the server's; a given one that differs is refused",
          arguments: [(nil, "+08:00", "+08:00"), (nil, nil, "+01:00"), ("+08:00", "+08:00", "+08:00"),
                      ("+05:30", nil, "+05:30"), ("+01:00", "+08:00", nil)] as [(String?, String?, String?)])
    func offsetUsed(given: String?, recorded: String?, used: String?) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        if let recorded { try Self.preset("2026-10-20", offset: recorded, in: output) }

        let (result, slack) = try await Self.archive([Self.november], offset: Self.winter, into: output,
                                                     given.map { ["utc_offset": .string($0)] } ?? [:])

        if let used {
            #expect(result.isError == false && text(result).contains(#""utc_offset":"\#(used)""#), "\(text(result))")
        } else {
            expectError(result, containing: ["utc_offset", "+01:00", "+08:00"])
            #expect(slack.calls.isEmpty)
        }
    }

    @Test("a manifest without a day file records no offset: the server's is used")
    func manifestOnly() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
            "newest_ts": #""1792497600.000100""#,
        ]))

        let (result, _) = try await Self.archive([Self.november], offset: Self.winter, into: output)

        #expect(result.isError == false && text(result).contains(#""utc_offset":"+01:00""#), "\(text(result))")
    }

    /// `since_date` 2026-10-20 is `1792447200` at +02:00 and `1792450800` at
    /// +01:00. 300 messages 60 s apart from `1792497600.000100`, one page of
    /// 200 per call: the first call stops at
    /// `1792497600 + 60 * 100 = 1792503600.000100`.
    // spectra-scenario: slack-chat-archive / The clock changes after the first archive / a since_date range continued in winter
    @Test("spec: since_date is midnight at the recorded offset, so an unfinished range of the summer is continued")
    func rangeContinues() async throws {
        let messages = (0..<300).reversed().map { "\(1_792_497_600 + 60 * $0).000100" }
        let since: [String: Value] = ["since_date": .string("2026-10-20")]
        let output = TemporaryDirectory()
        defer { output.remove() }
        let first = ArchiveRangeTests.paged(messages)
        let firstResult = await ArchiveToolTests.archive(
            try await Self.handler(first, offset: Self.summer, pages: 1), into: output, since)
        #expect(text(firstResult).contains(#""complete":false"#), "\(text(firstResult))")
        let second = ArchiveRangeTests.paged(messages)

        let result = await ArchiveToolTests.archive(
            try await Self.handler(second, offset: Self.winter, pages: 1), into: output, since)

        #expect(text(result).contains(#""new_messages":100"#), "\(text(result))")
        #expect(ArchiveRangeTests.history(first).map { $0.parameters["oldest"] } == ["1792447200"])
        #expect(ArchiveRangeTests.history(second).map(\.parameters)
                    == [["channel": "C01", "limit": "200", "oldest": "1792447200", "latest": "1792503600.000100"]])
    }

    // spectra-scenario: slack-chat-archive / Day files whose offset cannot be used / day files refused without utc_offset
    @Test("spec: a day file without a readable offset, or day files that disagree, refuse a call without utc_offset",
          arguments: [([("2026-10-20", nil)], ["2026-10-20.md", "no readable utc_offset"]),
                      ([("2026-10-20", "+02:00"), ("2026-10-21", nil)], ["2026-10-21.md", "no readable utc_offset"]),
                      ([("2026-10-20", "+02:00"), ("2026-10-30", "+01:00")],
                       ["different offsets", "+02:00", "2026-10-20.md", "+01:00", "2026-10-30.md"])]
              as [([(String, String?)], [String])])
    func unusable(files: [(String, String?)], phrases: [String]) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        for (day, offset) in files { try Self.preset(day, offset: offset, in: output) }
        let before = output.listing()

        let (result, slack) = try await Self.archive([Self.november], offset: Self.winter, into: output)

        expectError(result, containing: phrases)
        #expect(slack.calls.isEmpty)
        #expect(output.listing() == before)
    }

    /// The offset is read only from a regular file: a FIFO would block the
    /// call, a link would be read outside the archive.
    @Test("a first day file that is a link or a FIFO is refused without utc_offset, without being read",
          arguments: [true, false])
    func notRegular(link: Bool) async throws {
        let output = TemporaryDirectory()
        let elsewhere = TemporaryDirectory()
        defer { output.remove(); elsewhere.remove() }
        try Self.preset("2026-10-20", offset: "+08:00", in: elsewhere)
        try Self.preset("2026-10-21", offset: "+08:00", in: output)
        let file = output.url.appendingPathComponent("T01/C01/2026-10-20.md")
        if link {
            try FileManager.default.createSymbolicLink(
                at: file, withDestinationURL: elsewhere.url.appendingPathComponent("T01/C01/2026-10-20.md"))
        } else {
            try #require(mkfifo(file.path, 0o600) == 0)
        }

        let (result, slack) = try await Self.archive([Self.november], offset: Self.winter, into: output)

        expectError(result, containing: ["2026-10-20.md", "not a regular file"])
        #expect(slack.calls.isEmpty)
    }
}
