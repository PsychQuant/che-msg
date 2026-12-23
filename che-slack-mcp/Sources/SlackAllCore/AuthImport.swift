import Foundation
import SlackWebLib

/// One workspace's line in the import report.
public struct SlackImportResult: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        /// `auth.test` succeeded and both items were written. The result's
        /// workspace has the user id and domain `auth.test` gave.
        case imported
        /// Not verified, so nothing was written: the reason is the error
        /// class from `auth.test`, or why the credential could not be stored.
        case rejected(String)
        /// Verified, but writing its items failed or may have failed: the
        /// reason also says what the two items hold now.
        case notStored(String)
    }

    public let workspace: SlackWorkspace
    public let outcome: Outcome

    public init(workspace: SlackWorkspace, outcome: Outcome) {
        self.workspace = workspace
        self.outcome = outcome
    }
}

/// `slack-all auth import` (spec: slack-credentials, "Clipboard import").
///
/// Where the spec is silent:
/// - The index is read first, so a broken `SLACK_WORKSPACES` stops the
///   import before the user copies anything.
/// - A first read that is rejected, or input that ends at the cookie prompt,
///   clears the clipboard only when it holds `xox` (it may hold a token);
///   anything else the user had copied is left alone. The second read is
///   always cleared, before it is checked.
/// - A workspace without a string `id`, `domain`, `name` or `token` is skipped
///   and counted, as in the desktop import, so one incomplete entry does not
///   cost the complete ones. Its token, if it has one, is scrubbed from
///   output like the others, and none of its values is printed.
/// - The index is checked to fit one Keychain write right after the
///   workspace list is read, so a list that could not be stored is refused
///   before the user copies the cookie; the clipboard, which still holds
///   the list and its tokens, is then cleared.
/// - The cookie is taken without surrounding whitespace or a leading `d=`.
/// - A workspace whose team id or token the Keychain layout cannot hold is
///   rejected without calling `auth.test`; so is one whose `auth.test`
///   answers for a different team id.
/// - The user id and the domain in the index come from `auth.test`
///   (`SlackAuthTest.domain`), the name from the copied list. The archive
///   labels the user's own messages by that user id.
/// - A verified workspace whose items could not be written is reported
///   `notStored` and left out of the index (an earlier entry for it is kept).
/// - The index is merged by team id: a re-imported workspace's entry is
///   replaced in place, new ones are appended, others stay.
public struct SlackAuthImport: Sendable {
    /// Pasted into the console of `app.slack.com`. Safari's console has
    /// `copy()` (task 1.1), so no `navigator.clipboard.writeText` variant.
    public static let consoleCommand = "copy(JSON.stringify(Object.values(JSON.parse(localStorage.localConfig_v2).teams)"
        + ".map(t=>({id:t.id,domain:t.domain,name:t.name,token:t.token,user_id:t.user_id}))))"

    let store: SlackCredentialStore
    let indexLock: SlackIndexLock
    let client: SlackWebClient
    let clipboard: any SlackClipboard
    let terminal: any SlackAuthTerminal

    public init(store: SlackCredentialStore, indexLock: SlackIndexLock, client: SlackWebClient,
                clipboard: any SlackClipboard, terminal: any SlackAuthTerminal) {
        self.store = store
        self.indexLock = indexLock
        self.client = client
        self.clipboard = clipboard
        self.terminal = terminal
    }

    static let inputEnded = SlackAuthCommandError("Input ended before Enter was pressed; nothing was imported.")

    /// Runs the two copy steps, verifies and stores each workspace, prints
    /// one line per workspace, and returns the results.
    ///
    /// - Throws: `SlackCredentialError` when the index cannot be read;
    ///   `SlackIndexLockError` when another `slack-all` keeps the lock;
    ///   `SlackAuthCommandError` when input ends, a read is not what the step
    ///   asked for, the index would not fit one Keychain write, or it cannot
    ///   be written after an import.
    public func run() async throws -> [SlackImportResult] {
        let existing = try await store.workspaces()

        terminal.say("This reads the workspaces signed in on a web browser. If you are signed in only in the Slack desktop app, "
            + "press Control-C and run slack-all auth import --from-desktop instead.")
        terminal.say("Step 1 of 2: open https://app.slack.com in the browser where you are signed in to Slack and "
            + "open its JavaScript console (Safari: Develop > Show JavaScript Console). "
            + "Paste the next line there, not in this terminal, and press Return:")
        terminal.say(Self.consoleCommand)
        terminal.say("It copies the workspaces signed in on that browser. Then come back to this terminal and press Enter.")
        guard terminal.waitForEnter() else { throw Self.inputEnded }
        let first = clipboard.text()
        let copied: ClipboardWorkspaces
        do {
            copied = try ClipboardImport.workspaces(from: first)
        } catch {
            clearIfToken(first)
            throw error
        }

        // Names come from Slack's data and are not trusted to be free of
        // credentials: every line from here on is scrubbed of the tokens,
        // and once it is read, of the cookie.
        let candidates = copied.candidates
        var redact = copied.redaction
        let names = candidates.map(\.workspace.name).joined(separator: ", ")
        terminal.say(redact("Read \(candidates.count) workspace(s): \(names)."))
        if let skipped = copied.skippedLine { terminal.say(skipped) }
        let verifier = ImportVerifier(store: store, indexLock: indexLock, client: client, terminal: terminal)
        do {
            try verifier.checkIndexFits(candidates, existing: existing)
        } catch {
            clearClipboard()
            throw error
        }
        terminal.say("Step 2 of 2: in the developer tools' Storage tab, open Cookies for app.slack.com, "
            + "copy the value of the cookie named d, then press Enter here.")
        guard terminal.waitForEnter() else {
            clearIfToken(clipboard.text())
            throw Self.inputEnded
        }
        let second = clipboard.text()
        clearClipboard()
        let cookie = try ClipboardImport.cookie(from: second)
        redact = Redaction(secrets: redact.secrets + [cookie])

        return try await verifier.verifyAndStore(candidates, cookie: cookie, redact: redact)
    }

    /// 0 when at least one workspace was imported, else 1.
    public static func exitStatus(for results: [SlackImportResult]) -> Int32 {
        results.contains { $0.outcome == .imported } ? 0 : 1
    }

    /// Clears the clipboard when `text`, what it was last read as, may hold
    /// a token.
    private func clearIfToken(_ text: String?) {
        if text?.contains("xox") == true { clearClipboard() }
    }

    /// Clears the clipboard and says whether that worked.
    private func clearClipboard() {
        clipboard.clear()
        if clipboard.text() == nil {
            terminal.say("Cleared the clipboard.")
        } else {
            terminal.say("Warning: the clipboard could not be cleared; copy something else over it.")
        }
    }
}

/// What both imports do once they hold the workspace list and the cookie
/// (spec: slack-credentials, "Clipboard import"; "Desktop import" verifies
/// and stores "exactly as the clipboard import does"): the index the import
/// could leave is checked to fit one Keychain write ("Keychain credential
/// layout"); then each workspace is checked against the Keychain layout and
/// verified with `auth.test`; and only then, with `indexLock` held, are the
/// verified ones stored and merged into `SLACK_WORKSPACES` by team id. One
/// line is printed per workspace.
struct ImportVerifier: Sendable {
    let store: SlackCredentialStore
    let indexLock: SlackIndexLock
    let client: SlackWebClient
    let terminal: any SlackAuthTerminal

    /// Checks the index first (`checkIndexFits`, on the index read again
    /// now), verifies every one of `candidates` with `cookie`, then stores
    /// those that passed, in order. Each workspace's line is printed through
    /// `redact`: a rejection when it is known, the others once stored.
    ///
    /// - Throws: `SlackCredentialError` when the index cannot be read before
    ///   anything is written; `SlackIndexLockError` when the lock was not
    ///   taken, with nothing written; `SlackAuthCommandError` when the index
    ///   would not fit, before anything is written, or when it cannot be
    ///   read again or written after an import; `CancellationError`.
    func verifyAndStore(_ candidates: [ImportCandidate], cookie: String,
                        redact: Redaction) async throws -> [SlackImportResult] {
        try checkIndexFits(candidates, existing: try await store.workspaces())
        var checked: [Verification] = []
        for candidate in candidates {
            let verification = try await verify(candidate, cookie: cookie)
            if case .rejected(let result) = verification { terminal.say(redact(Self.line(for: result))) }
            checked.append(verification)
        }
        let verified = checked.compactMap(\.candidate)
        guard !verified.isEmpty else { return checked.compactMap(\.rejection) }

        var stored = try await indexLock.holding { try await storeAll(verified, cookie: cookie, redact: redact) }[...]
        // One result per candidate, in the candidates' order.
        return checked.compactMap { $0.rejection ?? stored.popFirst() }
    }

    /// Whether one candidate passed: with the identity `auth.test` gave, or
    /// the result that says why not.
    private enum Verification {
        case verified(ImportCandidate)
        case rejected(SlackImportResult)

        var candidate: ImportCandidate? {
            if case .verified(let candidate) = self { return candidate }
            return nil
        }

        var rejection: SlackImportResult? {
            if case .rejected(let result) = self { return result }
            return nil
        }
    }

    /// Stores each of `verified` and prints its line, then merges those that
    /// were stored into the index as read once more just before it is
    /// written, and writes it (only when one was). Call it with the lock
    /// held: no other `slack-all` then changes the index or an item in
    /// between. The index is not the one read when the import started (spec:
    /// "Clipboard import"): the import may have waited for Enter or for the
    /// `Slack Safe Storage` prompt since, and a workspace another `slack-all`
    /// imported or removed then is kept, or stays removed.
    ///
    /// The index is checked to fit once more, before the first write: it may
    /// have changed, and the domains from `auth.test` can be longer than the
    /// ones checked before.
    private func storeAll(_ verified: [ImportCandidate], cookie: String, redact: Redaction) async throws -> [SlackImportResult] {
        try checkIndexFits(verified, existing: try await store.workspaces())
        var results: [SlackImportResult] = []
        for candidate in verified {
            let result = await save(candidate, cookie: cookie)
            results.append(result)
            terminal.say(redact(Self.line(for: result)))
        }

        let imported = results.filter { $0.outcome == .imported }.map(\.workspace)
        guard !imported.isEmpty else { return results }
        let labels = imported.map(SlackAuthText.label).joined(separator: ", ")
        let current: [SlackWorkspace]
        do {
            current = try await store.workspaces()
        } catch {
            // Not "again": an import reads the index at its start, and would
            // stop there at the same error.
            throw SlackAuthCommandError(redact("The credentials of \(labels) were written, but SLACK_WORKSPACES was not "
                + "updated, because it could not be read: \(error) Until it can be read, slack-all cannot change it."))
        }
        do {
            try await store.saveWorkspaces(Self.merge(current, imported))
        } catch {
            throw SlackAuthCommandError(redact("\(error) The credentials of \(labels) were written, but SLACK_WORKSPACES "
                + "does not list them; run slack-all auth import again, or delete them with slack-all auth remove <team id>."))
        }
        return results
    }

    /// Throws, starting nothing, when the index this import could leave
    /// would not fit one Keychain write (spec: slack-credentials, "Keychain
    /// credential layout"). The index checked is `existing` merged with
    /// every candidate, as if all were imported, except that where a
    /// candidate replaces an entry the longer of the two is counted: the
    /// existing entry stays when the candidate is not imported. An index
    /// written from these candidates and `existing` is no longer than this
    /// one. Both imports call this as soon as they hold the workspace list,
    /// before the cookie step (the second copy, or the `Slack Safe Storage`
    /// prompt); `verifyAndStore` calls it again before the first `auth.test`,
    /// and on the verified workspaces before the first write.
    ///
    /// - Throws: `SlackAuthCommandError` giving the number of workspaces
    ///   when the index would not fit; `SlackKeychainWriteError` when it
    ///   would be refused for another reason.
    func checkIndexFits(_ candidates: [ImportCandidate], existing: [SlackWorkspace]) throws {
        let longest = try Self.longestMerge(existing, candidates.map(\.workspace))
        do {
            try store.checkWorkspaces(longest)
        } catch SlackKeychainWriteError.refused(_, reason: .lineTooLong) {
            throw SlackAuthCommandError("Nothing was imported: the workspace index SLACK_WORKSPACES would list up to "
                + "\(longest.count) workspaces (\(existing.count) already imported, \(longest.count - existing.count) new) "
                + "and would not fit in one Keychain write. Remove workspaces you no longer use with slack-all auth remove "
                + "<workspace>, or import fewer by signing out of some in the browser or the Slack desktop app, "
                + "then run the import again.")
        }
    }

    /// `merge(existing, imported)`, except that where an imported workspace
    /// replaces an entry, the one of the two whose index entry is longer is
    /// kept.
    static func longestMerge(_ existing: [SlackWorkspace], _ imported: [SlackWorkspace]) throws -> [SlackWorkspace] {
        try imported.reduce(into: existing) { merged, workspace in
            if let index = merged.firstIndex(where: { $0.teamID == workspace.teamID }) {
                if try SlackCredentialStore.indexEntryByteCount(workspace)
                    > SlackCredentialStore.indexEntryByteCount(merged[index]) {
                    merged[index] = workspace
                }
            } else {
                merged.append(workspace)
            }
        }
    }

    /// Checks one workspace against the Keychain layout, then with
    /// `auth.test`. Stores nothing; throws only `CancellationError`.
    private func verify(_ candidate: ImportCandidate, cookie: String) async throws -> Verification {
        let listed = candidate.workspace
        let credential = SlackCredential(teamID: listed.teamID, token: candidate.token, cookie: cookie)
        do {
            try store.check(credential)
        } catch {
            return .rejected(SlackImportResult(workspace: listed, outcome: .rejected("\(error)")))
        }
        do {
            let answer = try await client.authTest(credential: credential)
            guard answer.teamID == listed.teamID else {
                return .rejected(SlackImportResult(workspace: listed, outcome: .rejected("auth.test answered for team \(answer.teamID)")))
            }
            let workspace = SlackWorkspace(teamID: listed.teamID, domain: answer.domain ?? listed.domain, name: listed.name,
                                           userID: answer.userID)
            return .verified(ImportCandidate(workspace: workspace, token: candidate.token))
        } catch let error as SlackError {
            return .rejected(SlackImportResult(workspace: listed, outcome: .rejected(SlackAuthText.describe(error))))
        }
    }

    /// Stores one verified workspace's token and cookie.
    private func save(_ candidate: ImportCandidate, cookie: String) async -> SlackImportResult {
        let workspace = candidate.workspace
        do {
            try await store.save(SlackCredential(teamID: workspace.teamID, token: candidate.token, cookie: cookie))
            return SlackImportResult(workspace: workspace, outcome: .imported)
        } catch {
            return SlackImportResult(workspace: workspace, outcome: .notStored("\(error)"))
        }
    }

    static func line(for result: SlackImportResult) -> String {
        let label = SlackAuthText.label(result.workspace)
        switch result.outcome {
        case .imported: return "\(label): imported"
        case .rejected(let reason): return "\(label): rejected, \(reason)"
        case .notStored(let reason): return "\(label): not stored, \(reason)"
        }
    }

    /// `existing` with each of `imported` replacing the entry with its team
    /// id, or appended when there is none.
    static func merge(_ existing: [SlackWorkspace], _ imported: [SlackWorkspace]) -> [SlackWorkspace] {
        imported.reduce(into: existing) { merged, workspace in
            if let index = merged.firstIndex(where: { $0.teamID == workspace.teamID }) {
                merged[index] = workspace
            } else {
                merged.append(workspace)
            }
        }
    }
}

/// Replaces every occurrence of a secret with `<redacted>`, longest first so
/// a secret that contains another is replaced whole.
struct Redaction: Sendable {
    let secrets: [String]

    init(secrets: [String]) {
        self.secrets = Array(Set(secrets.filter { !$0.isEmpty })).sorted { $0.count > $1.count }
    }

    func callAsFunction(_ text: String) -> String {
        secrets.reduce(text) { $0.replacingOccurrences(of: $1, with: SlackCredential.redacted) }
    }
}
