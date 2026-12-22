import Foundation
import Testing
import SlackAllCore
import SlackWebLib

/// spec: slack-credentials — "Clipboard import": the index holds the
/// identity `auth.test` gave, not the one the browser had.
@Suite("slack-all auth import: the identity from auth.test")
struct ImportIdentityTests {
    let keychain = MemoryKeychain()
    let scratchLock = ScratchLock()

    var store: SlackCredentialStore { SlackCredentialStore(reader: keychain, writer: keychain) }

    /// Imports the list of alpha and beta with these `auth.test` answers.
    func runImport(_ answers: [String: String]) async throws -> (results: [SlackImportResult], terminal: ScriptedTerminal) {
        let clipboard = FakeClipboard()
        let terminal = ScriptedTerminal(clipboard: clipboard, copies: [Fake.clipboardList, Fake.cookie])
        let results = try await SlackAuthImport(store: store, indexLock: scratchLock.lock, client: fakeClient(TokenTransport(answers)),
                                                clipboard: clipboard, terminal: terminal).run()
        expectNoSecrets(terminal.lines)
        return (results, terminal)
    }

    // spectra-scenario: slack-credentials / Identity comes from auth.test / a stale user id and domain are replaced
    @Test("a user id and domain that auth.test does not confirm are replaced by its own; the name stays")
    func staleIdentityIsReplaced() async throws {
        let answer = Fake.authTestOK(team: "T01", user: "U99", url: "https://alpha-renamed.slack.com/")

        let (results, terminal) = try await runImport([Fake.alphaToken: answer])

        let verified = SlackWorkspace(teamID: "T01", domain: "alpha-renamed", name: "Alpha", userID: "U99")
        #expect(results.first == SlackImportResult(workspace: verified, outcome: .imported))
        #expect(try await store.workspaces() == [verified])
        #expect(terminal.lines.contains("Alpha (alpha-renamed, T01): imported"))
    }

    // spectra-scenario: slack-credentials / Identity comes from auth.test / which url gives a domain
    @Test("the domain comes from the url only when its host is one label and .slack.com", arguments: [
        ("https://alpha.slack.com/", "alpha"),
        ("https://Alpha.slack.com/", "alpha"),
        ("https://acme.enterprise.slack.com/", nil),
        ("https://alpha.slack.com.example.org/", nil),
        ("https://alpha-2.slack.com/", "alpha-2"),
        ("https://a%0Ab.slack.com/", nil),
        ("https://a%2Fb.slack.com/", nil),
        ("https://%20.slack.com/", nil),
        ("https://%C3%A9.slack.com/", nil),
        ("https://alphaslack.com/", nil),
        ("https://slack.com/", nil),
        ("https://.slack.com/", nil),
        ("alpha.slack.com", nil),
        ("", nil),
        (nil, nil),
    ] as [(String?, String?)])
    func domainFromURL(url: String?, domain: String?) async throws {
        #expect(SlackAuthTest(teamID: "T02", userID: "U02", url: url).domain == domain)

        _ = try await runImport([Fake.betaToken: Fake.authTestOK(team: "T02", user: "U02", url: url)])

        #expect(try await store.workspaces().map(\.domain) == [domain ?? "beta"])
    }

    @Test("every workspace is verified before the first one is stored")
    func verifiesAllFirst() async throws {
        let transport = TokenTransport([Fake.alphaToken: Fake.authTestOK(team: "T01", user: "U01"),
                                        Fake.betaToken: Fake.authTestOK(team: "T02", user: "U02")])
        let requestsAtFirstWrite = Counter()
        keychain.beforeNextWrite(to: "SLACK_TOKEN_T01") { requestsAtFirstWrite.set(transport.requests.count) }
        let clipboard = FakeClipboard()
        let terminal = ScriptedTerminal(clipboard: clipboard, copies: [Fake.clipboardList, Fake.cookie])

        _ = try await SlackAuthImport(store: store, indexLock: scratchLock.lock, client: fakeClient(transport),
                                      clipboard: clipboard, terminal: terminal).run()

        #expect(requestsAtFirstWrite.value == 2)
    }
}

/// One number, set from a hook and read by the test.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var number = 0
    var value: Int { lock.withLock { number } }
    func set(_ value: Int) { lock.withLock { number = value } }
}
