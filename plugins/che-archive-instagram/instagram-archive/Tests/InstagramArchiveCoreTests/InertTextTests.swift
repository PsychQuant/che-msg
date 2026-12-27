import Foundation
import Testing
@testable import InstagramArchiveCore

/// What the people in a conversation wrote must stay text when the archive is shown as Markdown.
@Suite struct InertTextTests {
    /// The file read by Foundation's Markdown parser.
    private func shown(_ markdown: String) throws -> AttributedString {
        try AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full))
    }

    private func written(_ messages: [String]) throws -> String {
        let scratch = try ScratchDirectory()
        let objects = try messages.map { text in
            #"{side: "them", text: \#(String(decoding: try JSONEncoder().encode(text), as: UTF8.self))}"#
        }
        let run = CommandRun.archive(try FakePage(messages: objects, "{buttons: false}"), into: scratch.url.path)
        #expect(run.code == 0, "\(run.printed)\(run.errors)")
        return try String(contentsOf: scratch.url.appending(path: try #require(try scratch.archives().first)), encoding: .utf8)
    }

    /// 300 random messages made of Markdown's own signs (seed 129), through the command.
    // spectra-scenario: instagram-archive / A conversation is written / random messages in the file
    @Test func `No message is interpreted as Markdown`() throws {
        var random = SeededGenerator(seed: 129)
        let parts = [
            "`", "```", "````", "~~~", "\n", "\n\n", "\r\n", "\u{2028}", " ", "    ", "> ", "# ", "- ", "\\", "*", "_", "|", "word", "字",
            "![x](https://example.com/p.png)", "<img src=\"https://example.com/p.png\">", "https://example.com/a", "[a]: https://example.com/b",
        ]
        var messages: [String] = []
        while messages.count < 300 {
            // The mark at each end keeps the page from trimming the message.
            let body = (0..<Int.random(in: 1...8, using: &random)).map { _ in parts.randomElement(using: &random)! }.joined()
            messages.append("«\(messages.count)\(body)»")
        }
        let markdown = try written(messages)
        let shown = try shown(markdown)
        #expect(shown.runs.allSatisfy { $0.imageURL == nil && $0.link == nil && $0.inlinePresentationIntent?.contains(.blockHTML) != true })

        // Each message is one code block with exactly its text.
        var blocks: [Int: String] = [:]
        for run in shown.runs {
            let code = run.presentationIntent?.components.first { if case .codeBlock = $0.kind { true } else { false } }
            if let code { blocks[code.identity, default: ""] += String(shown[run.range].characters) }
        }
        let expected = messages.map { $0.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: "\n") + "\n" }
        let given = Set(blocks.values)
        #expect(blocks.count == messages.count)
        for (number, text) in expected.enumerated() { #expect(given.contains(text), "message \(number): \(text.debugDescription)") }
    }

    // spectra-scenario: instagram-archive / A conversation is written / a picture address in a message
    @Test func `A picture address in a message loads nothing`() throws {
        let text = "![x](https://example.com/p.png)"
        let markdown = try written([text, "and\n```\n\(text)"])
        #expect(try shown(markdown).runs.allSatisfy { $0.imageURL == nil && $0.link == nil })
        #expect(markdown.contains("\n> \(text)\n"))
    }

    @Test func `The reason for an interruption is not interpreted either`() throws {
        let reason = "Error: ![x](https://example.com/p.png)\n# heading"
        let archive = ConversationArchive(
            capture: Capture(sections: [ConversationArchiveTests.section([ConversationArchiveTests.item("one", at: 100)])], interruption: reason),
            partner: FakePage.partner,
            capturedAt: Sample.now, calendar: Sample.calendar)
        let shown = try shown(archive.markdown)
        #expect(shown.runs.allSatisfy { $0.imageURL == nil && $0.link == nil })
        #expect(!archive.markdown.contains("\n# heading"))
        #expect(archive.markdown.contains("heading"))
    }
}
