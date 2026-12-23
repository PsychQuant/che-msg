import Foundation
import SlackWebLib

/// `slack-all auth remove <workspace>` (spec: slack-credentials, "Workspace
/// removal").
public struct SlackAuthRemove: Sendable {
    let store: SlackCredentialStore
    let indexLock: SlackIndexLock
    let terminal: any SlackAuthTerminal

    public init(store: SlackCredentialStore, indexLock: SlackIndexLock, terminal: any SlackAuthTerminal) {
        self.store = store
        self.indexLock = indexLock
        self.terminal = terminal
    }

    /// Removes the workspace whose team id or domain is `query` (ignoring
    /// case): deletes its token, then its cookie, then drops it from the
    /// index. Items go first so a failure leaves the index still naming the
    /// workspace, and running the command again finishes the job (an item
    /// already gone is not an error); the reverse order could leave a
    /// credential in the Keychain that no index entry points to.
    ///
    /// The query is matched against the index as read at the start. When no
    /// workspace matches, a team id whose token or cookie is in the Keychain
    /// all the same (an import that could not write the index, or was
    /// killed, leaves them) still has both deleted; otherwise nothing is.
    /// The entry is dropped from the index as read again after the deletes,
    /// so a workspace another `slack-all` imported or removed meanwhile is
    /// kept, or stays removed.
    /// When that index no longer lists the workspace, it is not written.
    /// `indexLock` is held from before the first delete until the index is
    /// written, so no other `slack-all` changes anything in between.
    ///
    /// - Throws: `SlackCredentialError` when the index cannot be read at the
    ///   start; `SlackIndexLockError` when the lock was not taken (nothing
    ///   is changed); `SlackAuthCommandError` when nothing is imported, the query
    ///   matches no workspace or more than one (nothing is changed), or a
    ///   delete, the second read of the index or its write fails. The query
    ///   is never repeated in a message, unless it is a team id with items
    ///   in the Keychain.
    public func run(_ query: String) async throws {
        let workspaces = try await store.workspaces()
        let matches = workspaces.filter { $0.matches(query) }
        if matches.isEmpty, await store.mayHoldCredential(teamID: query.uppercased()) {
            return try await indexLock.holding { try await removeUnlisted(teamID: query.uppercased()) }
        }
        guard !workspaces.isEmpty else {
            throw SlackAuthCommandError("No workspace is imported, so nothing was removed. \(SlackAuthText.importHint)")
        }
        guard matches.count == 1, let target = matches.first else {
            let labels = { (list: [SlackWorkspace]) in list.map(SlackAuthText.label).joined(separator: ", ") }
            throw matches.isEmpty
                ? SlackAuthCommandError("No imported workspace has that team id or domain, so nothing was removed. "
                    + "Imported: \(labels(workspaces)).")
                : SlackAuthCommandError("That team id or domain matches more than one workspace, so nothing was removed. "
                    + "Matches: \(labels(matches)).")
        }
        try await indexLock.holding { try await remove(target) }
    }

    /// Deletes the items of a team id the index did not list. Call it with
    /// the lock held: an import that was storing the workspace has ended
    /// then, and when it listed the workspace, that is removed as any other.
    private func removeUnlisted(teamID: String) async throws {
        if let listed = try await store.workspaces().first(where: { $0.teamID == teamID }) { return try await remove(listed) }
        do {
            try await store.deleteCredential(teamID: teamID)
        } catch {
            throw SlackAuthCommandError("\(error) Run slack-all auth remove \(teamID) again.")
        }
        terminal.say("Deleted \(SlackKeychain.tokenService(teamID: teamID)) and \(SlackKeychain.cookieService(teamID: teamID)). "
            + "SLACK_WORKSPACES listed no workspace \(teamID).")
    }

    /// Deletes `target`'s items, then drops it from the index. Call it with
    /// the lock held.
    private func remove(_ target: SlackWorkspace) async throws {
        let label = SlackAuthText.label(target)
        let again = "SLACK_WORKSPACES still lists \(label); run slack-all auth remove \(target.teamID) again."
        do {
            try await store.deleteCredential(teamID: target.teamID)
        } catch {
            throw SlackAuthCommandError("\(error) \(again)")
        }
        let token = SlackKeychain.tokenService(teamID: target.teamID)
        let cookie = SlackKeychain.cookieService(teamID: target.teamID)
        let current: [SlackWorkspace]
        do {
            current = try await store.workspaces()
        } catch {
            // Not `again`: the command would stop at the same error, when it
            // reads the index at its start.
            throw SlackAuthCommandError("Deleted \(token) and \(cookie), but the entry for \(label) was not taken out of "
                + "SLACK_WORKSPACES, because the index could not be read: \(error) Until it can be read, slack-all cannot "
                + "change it.")
        }
        do {
            if current.contains(where: { $0.teamID == target.teamID }) {
                try await store.saveWorkspaces(current.filter { $0.teamID != target.teamID })
            }
        } catch {
            throw SlackAuthCommandError("Deleted \(token) and \(cookie), but \(error) \(again)")
        }
        terminal.say("Removed \(label): deleted \(token) and \(cookie) and removed it from SLACK_WORKSPACES.")
    }
}
