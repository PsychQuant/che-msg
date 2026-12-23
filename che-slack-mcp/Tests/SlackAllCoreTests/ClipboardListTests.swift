import Foundation
import Testing
import SlackAllCore
import SlackWebLib

/// spec: slack-credentials — "Clipboard import": what the first step tells
/// the user, and what each kind of first clipboard read leads to. A fake
/// clipboard, a scripted terminal, an in-memory Keychain and a transport
/// that answers `auth.test` by token.
@Suite("slack-all auth import: the copied workspace list")
struct ClipboardListTests {
    /// In the skipped entries of a list; must never be printed.
    static let skippedToken = "xoxc-fake-skipped-3333"

    struct Run {
        let results: [SlackImportResult]?
        let terminal: ScriptedTerminal
        let clipboard: FakeClipboard
        let keychain: MemoryKeychain
        let transport: TokenTransport
        let error: (any Error)?

        var message: String? { (error as? SlackAuthCommandError)?.message }

        /// Everything the user saw.
        var output: String { (terminal.lines + (error.map { ["\($0)"] } ?? [])).joined(separator: "\n") }
    }

    /// Runs the import with the user copying `copies` in turn, one per
    /// Enter; `auth.test` accepts alpha's token only.
    func runImport(copies: [String?]) async -> Run {
        let clipboard = FakeClipboard()
        let keychain = MemoryKeychain()
        let transport = TokenTransport([Fake.alphaToken: Fake.authTestOK(team: "T01", user: "U01")])
        let terminal = ScriptedTerminal(clipboard: clipboard, copies: copies)
        let scratchLock = ScratchLock()
        let command = SlackAuthImport(store: SlackCredentialStore(reader: keychain, writer: keychain), indexLock: scratchLock.lock,
                                      client: fakeClient(transport), clipboard: clipboard, terminal: terminal)
        var results: [SlackImportResult]?
        var thrown: (any Error)?
        do { results = try await command.run() } catch { thrown = error }
        return Run(results: results, terminal: terminal, clipboard: clipboard, keychain: keychain,
                   transport: transport, error: thrown)
    }

    // MARK: - The first step

    // spectra-scenario: slack-credentials / The first step says where the line goes / the first step names the console and the desktop import
    @Test("before the console command, the user is told it goes into the browser's console, not this terminal, and about --from-desktop")
    func firstStep() async throws {
        let run = await runImport(copies: [])

        let command = try #require(run.terminal.lines.firstIndex(of: SlackAuthImport.consoleCommand))
        let before = run.terminal.lines[..<command].joined(separator: "\n")
        #expect(before.contains("JavaScript console"))
        #expect(before.contains("not in this terminal"))
        #expect(before.contains("slack-all auth import --from-desktop"))
    }

    // MARK: - A first read without a workspace to import

    /// What was copied, and the phrases that only this case's message holds.
    static let unusable: [(copied: String?, phrases: [String])] = [
        (nil, ["holds no text"]),
        ("  \n", ["holds no text"]),
        ("hello", ["is not JSON"]),
        ("not json \(skippedToken)", ["is not JSON"]),
        (#"[{"id":"T01""#, ["is not JSON"]),
        (#"{"teams":{}}"#, ["is JSON but not a list"]),
        ("5", ["is JSON but not a list"]),
        ("null", ["is JSON but not a list"]),
        (#""\#(skippedToken)""#, ["is JSON but not a list"]),
        ("[]", ["empty workspace list"]),
        ("[1,null]", ["is complete (2 read)", "string: id, domain, name, token."]),
        (#"[{"id":"T01","domain":"alpha","name":"Alpha","user_id":"U01"}]"#, ["is complete (1 read)", "string: token."]),
        (#"[{"id":"T01","domain":"alpha","name":null,"token":"\#(skippedToken)"}]"#,
         ["is complete (1 read)", "string: name."]),
    ]

    // spectra-scenario: slack-credentials / Each kind of unusable first read has its own message / what the first read holds decides the message
    @Test("each kind of unusable first read stops before the cookie step with its own message, quoting nothing", arguments: unusable)
    func unusableFirstRead(copied: String?, phrases: [String]) async throws {
        let run = await runImport(copies: [copied, Fake.cookie])

        #expect(run.results == nil)
        let message = try #require(run.message)
        for phrase in phrases { #expect(message.contains(phrase)) }
        // Only this case's phrase: the others belong to another message.
        let all = ["holds no text", "is not JSON", "is JSON but not a list", "empty workspace list", "is complete ("]
        #expect(all.filter { message.contains($0) }.count == 1)
        #expect(message.contains("Nothing was imported"))
        #expect(!run.output.contains(Self.skippedToken))
        #expect(!message.contains("alpha"))
        #expect(run.terminal.enters == 1)
        #expect(run.transport.requests.isEmpty)
        #expect(run.keychain.writes.isEmpty)
        #expect(run.clipboard.current == (copied?.contains("xox") == true ? nil : copied))
    }

    // MARK: - Some workspaces incomplete

    /// `alpha`, complete, between a workspace with a `domain` of null and
    /// one without `token` whose `name` is a number.
    static let withIncomplete = """
        [{"id":"T08","domain":null,"name":"Eight","token":"\(skippedToken)","user_id":"U08"},\
        {"id":"T01","domain":"alpha","name":"Alpha","token":"\(Fake.alphaToken)","user_id":"U01"},\
        {"id":"T09","domain":"skipped-nine","name":9,"user_id":"U09"}]
        """

    // spectra-scenario: slack-credentials / An incomplete workspace is skipped / two of three workspaces are incomplete
    @Test("alpha is imported; the two incomplete workspaces are skipped, with their number and the missing fields, and none of their values")
    func skipsIncomplete() async throws {
        let run = await runImport(copies: [Self.withIncomplete, Fake.cookie])

        #expect(run.error == nil)
        #expect(run.results == [SlackImportResult(workspace: Fake.alpha, outcome: .imported)])
        #expect(run.keychain.contents.keys.sorted() == ["SLACK_COOKIE_T01", "SLACK_TOKEN_T01", "SLACK_WORKSPACES"])
        #expect(run.terminal.lines.contains("Read 1 workspace(s): Alpha."))
        #expect(run.terminal.lines.contains("Skipped 2 workspaces in which one or more of these was missing or not a string: "
            + "domain, name, token."))
        for value in ["T08", "T09", "skipped-nine", "Eight", "U08", "U09", Self.skippedToken] {
            #expect(!run.output.contains(value))
        }
        #expect(run.clipboard.current == nil)
        expectNoSecrets(run.terminal.lines, run.error)
    }

    // spectra-scenario: slack-credentials / A workspace without a user id is imported / alpha's user_id is missing or not a string
    @Test("a workspace whose user_id is missing or not a string is imported with the user id auth.test answers",
          arguments: ["", #","user_id":null"#, #","user_id":7"#])
    func userIDIsOptional(field: String) async throws {
        let list = #"[{"id":"T01","domain":"alpha","name":"Alpha","token":"\#(Fake.alphaToken)"\#(field)}]"#

        let run = await runImport(copies: [list, Fake.cookie])

        #expect(run.error == nil)
        #expect(run.results == [SlackImportResult(workspace: Fake.alpha, outcome: .imported)])
        #expect(!run.output.contains("Skipped"))
        expectNoSecrets(run.terminal.lines, run.error)
    }

    @Test("a complete workspace whose name holds a skipped workspace's token is printed with it redacted")
    func skippedTokenIsScrubbed() async throws {
        let list = """
            [{"id":"T01","domain":"alpha","name":"Alpha \(Self.skippedToken)","token":"\(Fake.alphaToken)","user_id":"U01"},\
            {"id":"T08","token":"\(Self.skippedToken)"}]
            """

        let run = await runImport(copies: [list, Fake.cookie])

        #expect(run.error == nil)
        #expect(run.terminal.lines.contains("Alpha <redacted> (alpha, T01): imported"))
        #expect(!run.output.contains(Self.skippedToken))
    }
}
