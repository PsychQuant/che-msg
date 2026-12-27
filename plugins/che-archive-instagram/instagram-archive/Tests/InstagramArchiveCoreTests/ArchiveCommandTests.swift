import Foundation
import Testing
@testable import InstagramArchiveCore

@Suite struct ArchiveCommandTests {
    static let url = "https://www.instagram.com/direct/t/100200300/"

    final class Run {
        var printed = ""
        var errors = ""
        var code: Int32 = -1
    }

    private func run(_ arguments: [String], on page: FakePage) -> Run {
        let run = Run()
        let command = ArchiveCommand(
            openPage: { _, _ in page }, pause: {}, now: { Sample.now }, calendar: Sample.calendar,
            output: { run.printed += $0 + "\n" }, errorOutput: { run.errors += $0 + "\n" })
        run.code = command.run(arguments)
        return run
    }

    // spectra-scenario: instagram-archive / Files and exit codes / a complete and an incomplete run
    @Test(arguments: [("{}", true), ("{card: false}", false)])
    func `Name, content, output and exit code agree`(change: String, complete: Bool) throws {
        let scratch = try ScratchDirectory()
        let run = run(
            ["archive", "--profile", "Work", "--url", Self.url, "--partner", FakePage.partner, "--output", scratch.url.path],
            on: try FakePage(messages: Sample.conversation(60), change))
        #expect(run.code == (complete ? 0 : 3))
        let files = try FileManager.default.contentsOfDirectory(atPath: scratch.url.path)
        let file = try #require(files.first)
        #expect(files == ["example_partner-20261227-103000\(complete ? "" : "-incomplete").md"])
        let text = try String(contentsOfFile: scratch.url.path + "/" + file, encoding: .utf8)
        for said in [text, run.printed] {
            #expect(said.contains("不完整") == !complete)
            #expect(said.contains("完整"))
        }
        #expect(text.contains("> message 60."))
        #expect(!(run.printed + run.errors).contains("message 60."))
        #expect(run.printed.contains(file))
    }

    // spectra-scenario: instagram-archive / Another person's conversation / command lines that stop
    @Test(arguments: [
        (["archive", "--profile", "Work", "--url", url, "--partner", "someone_else", "--output", "OUT"], 1),
        (["archive", "--profile", "Work", "--url", url, "--output", "OUT"], 2),
        (["archive", "--url", url, "--partner", "example_partner", "--output", "OUT"], 2),
        (["archive", "--profile", "", "--url", url, "--partner", "example_partner", "--output", "OUT"], 2),
        (["archive", "--profile", "Work", "--url", url, "--partner", "example_partner", "--output", "relative"], 2),
        (["archive", "--profile", "Work", "--url", url, "--partner", "../x", "--output", "OUT"], 2),
        (["partner", "--profile", "Work", "--url", "https://www.instagram.com/direct/inbox/"], 2),
        (["partner", "--profile", "Work", "--url", "https://example.com/direct/t/100200300/"], 2),
        (["partner", "--profile", "Work", "--url", url, "--what", "x"], 2),
        (["send"], 2), ([], 2),
    ] as [([String], Int32)])
    func `A command that cannot be right writes nothing`(arguments: [String], code: Int32) throws {
        let scratch = try ScratchDirectory()
        let page = try FakePage(messages: Sample.conversation(60))
        let run = run(arguments.map { $0 == "OUT" ? scratch.url.path : $0 }, on: page)
        #expect(run.code == code)
        #expect(!run.errors.isEmpty)
        #expect(!page.requests.contains { $0.action == .read })
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.url.path).isEmpty)
    }

    @Test func `The partner is printed without reading messages`() throws {
        let page = try FakePage(messages: Sample.conversation(60))
        let run = run(["partner", "--profile", "Work", "--url", Self.url], on: page)
        #expect(run.code == 0)
        #expect(run.printed.contains("example_partner"))
        #expect(page.requests.map(\.action) == [.state])
    }

    @Test func `A refused directory stops before the page is touched`() throws {
        let scratch = try ScratchDirectory()
        let page = try FakePage(messages: Sample.conversation(60))
        let run = run(
            ["archive", "--profile", "Work", "--url", Self.url, "--partner", FakePage.partner,
             "--output", scratch.url.path + "/.claude/rules"], on: page)
        #expect(run.code == 1)
        #expect(run.errors.contains(".claude"))
        #expect(page.requests.isEmpty)
    }
}
