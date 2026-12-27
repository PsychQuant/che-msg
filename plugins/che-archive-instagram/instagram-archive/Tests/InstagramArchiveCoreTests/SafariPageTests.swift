import Foundation
import Testing
@testable import InstagramArchiveCore

/// `safari-browser` is a small shell script here; no browser is involved.
@Suite struct SafariPageTests {
    let scratch: ScratchDirectory

    init() throws { scratch = try ScratchDirectory() }

    private func page(_ body: String) throws -> SafariPage {
        let tool = scratch.url.appending(path: "safari-browser")
        try "#!/bin/bash\nhere='\(scratch.url.path)'\n\(body)\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
        let script = try PageScript(contentsOf: FakePage.pluginDirectory.appending(path: "scripts/instagram-page.js"))
        return SafariPage(executable: tool, profile: "Work", thread: FakePage.thread, script: script, timeout: 3)
    }

    // spectra-scenario: instagram-archive / A call to safari-browser / arguments of one call
    @Test func `A call names the profile and the conversation`() throws {
        let page = try page("""
            printf '%s\\n' "$@" > "$here/arguments"
            cp "$3" "$here/script.js"
            echo '{"partner":"example_partner","scrollTop":0,"scrollHeight":900,"clientHeight":800,"profileCard":null}'
            """)
        let request = PageRequest(action: .partner, thread: FakePage.thread)
        #expect(try page.partner(in: FakePage.thread) == "example_partner")
        let arguments = try String(contentsOf: scratch.url.appending(path: "arguments"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
        try #require(arguments.count == 7)
        #expect(arguments[0...1] == ["js", "--file"])
        #expect(arguments[3...] == ["--profile", "Work", "--url", "instagram.com/direct/t/100200300"])
        #expect(try String(contentsOf: scratch.url.appending(path: "script.js"), encoding: .utf8) == page.script.expression(for: request))
        #expect(!FileManager.default.fileExists(atPath: arguments[2]))
    }

    // spectra-scenario: instagram-archive / A call to safari-browser / a failing call
    @Test func `A failing call does not show other tabs`() throws {
        let page = try page("""
            echo 'Error: no match' >&2; echo '  https://example.com/another-tab' >&2; exit 1
            """)
        #expect(throws: PageError.safariBrowser("Error: no match")) {
            try page.reply(to: PageRequest(action: .state, thread: FakePage.thread))
        }
    }

    // spectra-scenario: instagram-archive / Something is missing / a call that hangs on the way
    @Test func `What was read before a call that hangs is written`() throws {
        let page = try page("""
            trap '' TERM
            state='"scrollTop":-100,"scrollHeight":900,"clientHeight":800,"profileCard":-100'
            item='{"kind":"text","text":"hello","href":null,"y":300,"height":40,"width":100,"dl":60,"dr":640,"role":null}'
            case $(tail -c 200 "$3") in
                *'"action":"read"'*)
                    if [ -e "$here/read" ]; then for i in 1 2 3 4 5 6 7 8 9 10; do sleep 1; done; fi
                    touch "$here/read"; echo "{$state,\\"items\\":[$item]}" ;;
                *) echo "{$state}" ;;
            esac
            """)
        let output = try scratch.directory("out")
        let run = CommandRun.archive(page, into: output.path)
        #expect(run.code == 3, "\(run.errors)")
        #expect(run.printed.contains("沒有結束"))
        #expect(try scratch.archives() == ["out/example_partner-20261227-103000-incomplete.md"])
    }

    @Test func `A dialog that blocks the page stops the reading`() throws {
        let page = try page("""
            echo '⚠ BLOCKING DIALOG in this tab' >&2
            echo '{"partner":"example_partner","scrollTop":0,"scrollHeight":900,"clientHeight":800}'
            """)
        #expect(throws: PageError.safariBrowser("⚠ BLOCKING DIALOG in this tab")) {
            try page.reply(to: PageRequest(action: .state, thread: FakePage.thread))
        }
    }
}
