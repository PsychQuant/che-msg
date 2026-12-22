import Foundation
import Testing
import SlackAllCore
import SlackWebLib

/// spec: slack-credentials — "One slack-all changes the stored workspaces at
/// a time". Two commands run at once over one in-memory Keychain and one
/// lock file in a temporary folder, as two `slack-all` processes would: a
/// `flock` belongs to the open file, so it holds between them here too
/// (`SlackIndexLockTests` checks another process).
@Suite("Two slack-all commands at once")
struct IndexLockingTests {
    let keychain: MemoryKeychain
    let scratchLock = ScratchLock()

    init() async throws {
        keychain = MemoryKeychain([
            "SLACK_WORKSPACES": try await indexValue([Fake.alpha, Fake.beta]),
            "SLACK_TOKEN_T01": Fake.alphaToken, "SLACK_COOKIE_T01": Fake.cookie,
            "SLACK_TOKEN_T02": Fake.betaToken, "SLACK_COOKIE_T02": Fake.cookie,
        ])
    }

    var store: SlackCredentialStore { SlackCredentialStore(reader: keychain, writer: keychain) }

    func removal() -> SlackAuthRemove { removal(lock: scratchLock.lock) }

    func removal(lock: SlackIndexLock) -> SlackAuthRemove {
        SlackAuthRemove(store: store, indexLock: lock, terminal: ScriptedTerminal(clipboard: FakeClipboard()))
    }

    /// Imports alpha again; `auth.test` rejects beta.
    func importAlpha(lock: SlackIndexLock) async throws -> [SlackImportResult] {
        let clipboard = FakeClipboard()
        let transport = TokenTransport([Fake.alphaToken: Fake.authTestOK(team: "T01", user: "U01")])
        return try await SlackAuthImport(store: store, indexLock: lock, client: fakeClient(transport), clipboard: clipboard,
                                         terminal: ScriptedTerminal(clipboard: clipboard, copies: [Fake.clipboardList, Fake.cookie])).run()
    }

    /// spectra-scenario: slack-credentials / Two removals at once / a removal that starts during another one
    @Test("beta's removal, started after alpha's removal has read the index, does not bring either back")
    func twoRemovals() async throws {
        let other = OtherCommand()
        let second = removal()
        keychain.beforeNextWrite(to: "SLACK_WORKSPACES") { await other.start { try await second.run("beta") } }

        try await removal().run("alpha")
        try await other.finish()

        #expect(try await store.workspaces() == [])
        #expect(keychain.contents.keys.sorted() == ["SLACK_WORKSPACES"])
    }

    /// spectra-scenario: slack-credentials / Import and removal of the same workspace / a removal that starts between the token and the cookie
    @Test("alpha's removal, started between the token and the cookie of its import, leaves no half of it")
    func importAgainstRemoval() async throws {
        let other = OtherCommand()
        let second = removal()
        keychain.beforeNextWrite(to: "SLACK_COOKIE_T01") { await other.start { try await second.run("alpha") } }

        let results = try await importAlpha(lock: scratchLock.lock)
        try await other.finish()

        #expect(results.first?.outcome == .imported)
        #expect(try await store.workspaces() == [Fake.beta])
        #expect(keychain.contents.keys.sorted() == ["SLACK_COOKIE_T02", "SLACK_TOKEN_T02", "SLACK_WORKSPACES"])
    }

    /// spectra-scenario: slack-credentials / The lock stays taken / import and removal give up while the lock is held
    @Test("an import and a removal that do not get the lock in time change nothing and say so")
    func lockStaysTaken() async throws {
        let before = keychain.contents
        let impatient = scratchLock.lock(timeout: 0.2)

        try await scratchLock.lock.holding {
            let importError = await #expect(throws: SlackIndexLockError.self) { _ = try await importAlpha(lock: impatient) }
            let removeError = await #expect(throws: SlackIndexLockError.self) { try await removal(lock: impatient).run("alpha") }
            #expect(importError?.description.contains("Nothing was changed") == true)
            #expect(removeError?.description.contains("Nothing was changed") == true)
        }

        #expect(keychain.contents == before)
        #expect(keychain.writes.isEmpty)
        #expect(keychain.deletes.isEmpty)
    }

    /// Waiting for Enter can take minutes; another command must not have to
    /// wait for it. The lock file is made first, so that it can be tried.
    @Test("the lock is free at each Enter and at each auth.test of an import, and taken while it writes")
    func heldOnlyWhileWriting() async throws {
        try await scratchLock.lock.holding {}
        let scratchLock = self.scratchLock
        let observed = Observations()
        let clipboard = FakeClipboard()
        let transport = TokenTransport([Fake.alphaToken: Fake.authTestOK(team: "T01", user: "U01")]) {
            observed.add("auth.test", free: scratchLock.isFree)
        }
        let terminal = ScriptedTerminal(clipboard: clipboard, copies: [Fake.clipboardList, Fake.cookie]) { _ in
            observed.add("Enter", free: scratchLock.isFree)
        }
        for service in ["SLACK_TOKEN_T01", "SLACK_COOKIE_T01", "SLACK_WORKSPACES"] {
            keychain.beforeNextWrite(to: service) { observed.add(service, free: scratchLock.isFree) }
        }

        _ = try await SlackAuthImport(store: store, indexLock: scratchLock.lock, client: fakeClient(transport), clipboard: clipboard,
                                      terminal: terminal).run()

        #expect(observed.all == ["Enter: free", "Enter: free", "auth.test: free", "auth.test: free",
                                 "SLACK_TOKEN_T01: taken", "SLACK_COOKIE_T01: taken", "SLACK_WORKSPACES: taken"])
        #expect(scratchLock.isFree)
    }
}

/// Whether the lock was free at each moment looked at, in order.
final class Observations: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    var all: [String] { lock.withLock { log } }
    func add(_ moment: String, free: Bool) { lock.withLock { log.append("\(moment): \(free ? "free" : "taken")") } }
}

/// The other `slack-all`, started from inside the first one's work.
final class OtherCommand: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, any Error>?
    private var ended = false

    /// Starts `work` and returns when it has ended, or after 300 ms. Without
    /// a lock it runs to its end in that time; with one it is left waiting
    /// for the first command, so it is not waited for any longer here.
    func start(_ work: @escaping @Sendable () async throws -> Void) async {
        lock.withLock {
            task = Task {
                defer { lock.withLock { ended = true } }
                try await work()
            }
        }
        for _ in 0..<30 where !lock.withLock({ ended }) {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// Waits for the command to end; fails when it was never started.
    func finish() async throws {
        let task = try #require(lock.withLock { self.task }, "the other command was never started")
        try await task.value
    }
}
