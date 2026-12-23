import Foundation

/// Why a Keychain item could not be used. Every case names the item's
/// service (spec: slack-credentials, "Credential lookup is bounded": a
/// missing item is reported naming the service, not the value); no case
/// holds an item's content.
public enum SlackCredentialError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    /// The item does not exist (or is empty).
    case absent(service: String)
    /// Reading the item was still running after `after` seconds and was stopped.
    case timedOut(service: String, after: TimeInterval)
    /// `security` failed or printed something that is not a value.
    case unavailable(service: String, reason: String)
    /// `SLACK_WORKSPACES` holds something other than the base64 of a JSON
    /// array of workspace objects. The reason is a fixed phrase, never the
    /// content.
    case malformedIndex(reason: String)

    public var service: String {
        switch self {
        case .absent(let service), .timedOut(let service, _), .unavailable(let service, _):
            return service
        case .malformedIndex:
            return SlackKeychain.workspacesService
        }
    }

    public var description: String {
        let item = "Keychain item \(service)"
        switch self {
        case .absent:
            return "\(item) is not stored (account \(SlackKeychain.account))."
        case .timedOut(_, let seconds):
            return "Reading \(item) did not finish within \(formatSeconds(seconds)) s."
        case .unavailable(_, let reason):
            return "Reading \(item) failed: \(reason)."
        case .malformedIndex(let reason):
            return "\(item) \(reason)."
        }
    }

    public var errorDescription: String? { description }
}

/// A token and cookie that `SlackCredentialStore.save` did not store, and
/// what it left in the Keychain instead (spec: slack-credentials, "A token
/// and its cookie are stored as a pair"). It holds no value, old or new.
public struct SlackCredentialSaveError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    /// What the workspace's two items hold now. A closed list.
    public enum Outcome: Equatable, Sendable, CaseIterable {
        /// Nothing was written: an item that is there could not be read, so
        /// it could not have been put back.
        case unchanged
        /// Both hold the values they held before: put back, or never changed.
        case restored
        /// Neither exists; there was no earlier pair.
        case deleted
        /// Neither exists; there was an earlier pair, writing it back failed,
        /// and the items no longer held it or could not be read.
        case earlierLost
        /// Undoing the write failed, so they may not belong together.
        case uncertain
    }

    public let teamID: String
    /// The error that stopped the save, naming the item.
    public let reason: String
    public let outcome: Outcome

    public var description: String {
        let items = "\(SlackKeychain.tokenService(teamID: teamID)) and \(SlackKeychain.cookieService(teamID: teamID))"
        switch outcome {
        case .unchanged:
            return "\(reason) Nothing was changed for this workspace, because what is stored could not be put back. "
                + "If this keeps happening, run slack-all auth remove \(teamID), or, when that fails too, delete the item in "
                + "Keychain Access; then import the workspace again."
        case .restored:
            return "\(reason) The earlier session is still stored, in \(items)."
        case .deleted:
            return "\(reason) \(items) were both deleted, so no token is left without its cookie."
        case .earlierLost:
            return "\(reason) The earlier session could not be put back, so \(items) were both deleted; "
                + "import the workspace again."
        case .uncertain:
            return "\(reason) Undoing the write failed too, so \(items) may not belong together; import the workspace again."
        }
    }

    public var errorDescription: String? { description }
}

/// Reads and writes the per-workspace credential layout described on
/// `SlackKeychain`. It holds no value between calls: every call reads the
/// Keychain again, so a re-import is seen at once and nothing outlives the
/// call that needed it.
public struct SlackCredentialStore: Sendable {
    public let reader: any KeychainItemReader
    public let writer: any KeychainItemWriter

    public init(reader: any KeychainItemReader = SecurityCLIKeychainReader(),
                writer: any KeychainItemWriter = SecurityCLIKeychainWriter()) {
        self.reader = reader
        self.writer = writer
    }

    /// The workspaces in `SLACK_WORKSPACES`, in stored order.
    ///
    /// Nothing imported is an empty list: the index item does not exist (no
    /// import has run) or holds `[]` (every workspace was removed). Callers
    /// tell "nothing imported" from "Keychain broken" by empty list versus
    /// thrown error.
    ///
    /// - Throws: `SlackCredentialError` naming `SLACK_WORKSPACES` when the
    ///   item cannot be read (`timedOut`, `unavailable`), or is not standard
    ///   base64 with padding of a JSON array of objects with string
    ///   `team_id`, `domain`, `name` and `user_id` (`malformedIndex`).
    public func workspaces() async throws -> [SlackWorkspace] {
        let service = SlackKeychain.workspacesService
        let stored: String
        do {
            stored = try await value(of: service)
        } catch SlackCredentialError.absent {
            return []
        }
        // Strict: no whitespace, no URL-safe alphabet, padding required.
        guard let json = Data(base64Encoded: stored) else {
            throw SlackCredentialError.malformedIndex(reason: "is not valid base64")
        }
        do {
            return try JSONDecoder().decode([SlackWorkspace].self, from: json)
        } catch DecodingError.dataCorrupted(let context) where context.codingPath.isEmpty {
            throw SlackCredentialError.malformedIndex(reason: "is not valid JSON")
        } catch {
            // DecodingError descriptions can quote the content; use a fixed phrase.
            throw SlackCredentialError.malformedIndex(
                reason: "is not a JSON array of objects with string team_id, domain, name and user_id")
        }
    }

    /// The token in `SLACK_TOKEN_<teamID>` and the cookie in
    /// `SLACK_COOKIE_<teamID>`. The index is not consulted: choosing the
    /// workspace is the caller's job.
    ///
    /// A call made while an import stores this workspace again can get the
    /// new token with the old cookie: the Keychain has no transaction across
    /// two items, and the reads take no lock, because a tool call would then
    /// wait for the import. Slack answers such a pair with an invalid
    /// session, and the next call reads the new pair.
    ///
    /// - Throws: `SlackCredentialError` naming the first item that is
    ///   missing or cannot be read, token first.
    public func credential(for teamID: String) async throws -> SlackCredential {
        let token = try await value(of: SlackKeychain.tokenService(teamID: teamID))
        let cookie = try await value(of: SlackKeychain.cookieService(teamID: teamID))
        return SlackCredential(teamID: teamID, token: token, cookie: cookie)
    }

    /// Writes the token to `SLACK_TOKEN_<teamID>`, then the cookie to
    /// `SLACK_COOKIE_<teamID>`, or undoes what it wrote: a new token beside
    /// an old cookie is a pair that `auth.test` never accepted.
    ///
    /// Both are checked, and the values there now are read, before either is
    /// written. When a write fails or may have failed, both earlier values
    /// are written back, not only the first, because a write that timed out
    /// may still have happened. When writing one back fails, both items are
    /// read: a write that keeps failing may have changed nothing, and an
    /// earlier pair that is still there is kept. Without an earlier pair, or
    /// when the items do not hold it, both are deleted. The earlier values
    /// stay inside this call. A process killed between the two writes is not
    /// covered: the Keychain has no transaction across two items.
    ///
    /// - Throws: `SlackKeychainWriteError.refused` naming the item when
    ///   either value fails its check, with nothing read or written;
    ///   `SlackCredentialSaveError` otherwise, saying what the two items hold
    ///   (after a token write fails, the cookie is not attempted).
    public func save(_ credential: SlackCredential) async throws {
        try check(credential)
        let earlier: SlackCredential?
        do {
            earlier = try await storedPair(teamID: credential.teamID)
        } catch {
            throw SlackCredentialSaveError(teamID: credential.teamID, reason: "\(error)", outcome: .unchanged)
        }
        do {
            try await write(credential)
        } catch {
            throw SlackCredentialSaveError(teamID: credential.teamID, reason: "\(error)",
                                           outcome: await undo(teamID: credential.teamID, earlier: earlier))
        }
    }

    /// The stored token and cookie, or nil when either item does not exist:
    /// one without the other is no session. Throws when either cannot be
    /// read.
    private func storedPair(teamID: String) async throws -> SlackCredential? {
        let token = try await valueIfPresent(of: SlackKeychain.tokenService(teamID: teamID))
        let cookie = try await valueIfPresent(of: SlackKeychain.cookieService(teamID: teamID))
        guard let token, let cookie else { return nil }
        return SlackCredential(teamID: teamID, token: token, cookie: cookie)
    }

    private func write(_ credential: SlackCredential) async throws {
        for (service, value) in Self.items(of: credential) { try await writer.write(service: service, value: value) }
    }

    /// Puts `earlier` back, or deletes both items when there is none or they
    /// do not hold it afterwards. Both writes, and both deletes, are tried
    /// even when the first one fails.
    private func undo(teamID: String, earlier: SlackCredential?) async -> SlackCredentialSaveError.Outcome {
        if let earlier {
            var written = true
            for (service, value) in Self.items(of: earlier) {
                do { try await writer.write(service: service, value: value) } catch { written = false }
            }
            if written { return .restored }
            // A failed write says nothing about what the item holds.
            if let stored = try? await storedPair(teamID: teamID), stored == earlier { return .restored }
        }
        var allDeleted = true
        for service in [SlackKeychain.tokenService(teamID: teamID), SlackKeychain.cookieService(teamID: teamID)] {
            do { try await writer.delete(service: service) } catch { allDeleted = false }
        }
        guard allDeleted else { return .uncertain }
        return earlier == nil ? .deleted : .earlierLost
    }

    /// Throws `SlackKeychainWriteError.refused`, naming the item, when
    /// `save` would refuse `credential`; starts nothing. Lets the importer
    /// skip `auth.test` for a credential it could not store anyway.
    public func check(_ credential: SlackCredential) throws {
        for (service, value) in Self.items(of: credential) { try writer.check(service: service, value: value) }
    }

    private static func items(of credential: SlackCredential) -> [(String, String)] {
        [
            (SlackKeychain.tokenService(teamID: credential.teamID), credential.token),
            (SlackKeychain.cookieService(teamID: credential.teamID), credential.cookie),
        ]
    }

    /// Whether either item of `teamID` is in the Keychain, or could not be
    /// read, so that it may be; false for a team id the layout cannot hold.
    /// The index is not consulted.
    public func mayHoldCredential(teamID: String) async -> Bool {
        for service in [SlackKeychain.tokenService(teamID: teamID), SlackKeychain.cookieService(teamID: teamID)] {
            guard KeychainWritePolicy.serviceRefusal(service) == nil else { return false }
            if await reader.read(service: service) != .absent { return true }
        }
        return false
    }

    /// Deletes `SLACK_TOKEN_<teamID>`, then `SLACK_COOKIE_<teamID>`. An item
    /// that is already gone is not an error, so a removal that stopped
    /// half-way can be run again. The index is not touched.
    ///
    /// - Throws: `SlackKeychainDeleteError` naming the first item that was
    ///   refused or may not have been deleted; after a token delete fails,
    ///   the cookie is not attempted.
    public func deleteCredential(teamID: String) async throws {
        try await writer.delete(service: SlackKeychain.tokenService(teamID: teamID))
        try await writer.delete(service: SlackKeychain.cookieService(teamID: teamID))
    }

    /// Replaces `SLACK_WORKSPACES` with `workspaces`, in the given order, as
    /// the standard base64 (with padding) of their JSON array. Keys are
    /// sorted so the same list always gives the same value; any name, in any
    /// script, passes the write path's character check once in base64.
    ///
    /// - Throws: `SlackKeychainWriteError` naming `SLACK_WORKSPACES`.
    public func saveWorkspaces(_ workspaces: [SlackWorkspace]) async throws {
        try await writer.write(service: SlackKeychain.workspacesService, value: Self.indexValue(workspaces))
    }

    /// Throws what `saveWorkspaces(workspaces)` would be refused with, and
    /// starts nothing: the same value goes through the writer's own `check`,
    /// so with `SecurityCLIKeychainWriter` an index whose `security -i` line
    /// would be longer than 4094 bytes is refused (`lineTooLong`). Lets an
    /// import find out before it writes any credential.
    ///
    /// - Throws: `SlackKeychainWriteError.refused` naming `SLACK_WORKSPACES`.
    public func checkWorkspaces(_ workspaces: [SlackWorkspace]) throws {
        try writer.check(service: SlackKeychain.workspacesService, value: Self.indexValue(workspaces))
    }

    /// The bytes `workspace` takes in the index's JSON: its object, without
    /// the comma between entries. The JSON of n entries is 2 + their sum +
    /// (n - 1) bytes, so two candidates for one place in the index can be
    /// compared without encoding the whole index.
    public static func indexEntryByteCount(_ workspace: SlackWorkspace) throws -> Int {
        try indexEncoder().encode(workspace).count
    }

    /// The value `saveWorkspaces` writes for `workspaces`.
    static func indexValue(_ workspaces: [SlackWorkspace]) throws -> String {
        try indexEncoder().encode(workspaces).base64EncodedString()
    }

    private static func indexEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    /// The value of one item, nil when it does not exist, or the error
    /// naming it.
    private func valueIfPresent(of service: String) async throws -> String? {
        do {
            return try await value(of: service)
        } catch SlackCredentialError.absent {
            return nil
        }
    }

    /// The value of one item, or the error naming it.
    private func value(of service: String) async throws -> String {
        switch await reader.read(service: service) {
        case .found(let value): return value
        case .absent: throw SlackCredentialError.absent(service: service)
        case .timedOut(let seconds): throw SlackCredentialError.timedOut(service: service, after: seconds)
        case .unavailable(let reason): throw SlackCredentialError.unavailable(service: service, reason: reason)
        }
    }
}
