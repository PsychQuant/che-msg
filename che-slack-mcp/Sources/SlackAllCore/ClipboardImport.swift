import Foundation
import SlackWebLib

/// One workspace as the console command copies it. Holds a token, so its
/// description shows only the team id.
struct ImportCandidate: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let workspace: SlackWorkspace
    let token: String

    var description: String { "ImportCandidate(teamID: \(workspace.teamID), token: \(SlackCredential.redacted))" }
    var debugDescription: String { description }
    var customMirror: Mirror {
        Mirror(self, children: ["workspace": workspace, "token": SlackCredential.redacted], displayStyle: .struct)
    }
}

/// The workspace list of the first clipboard read.
struct ClipboardWorkspaces: Sendable {
    /// The complete workspaces, in the order copied; at least one.
    let candidates: [ImportCandidate]
    /// How many incomplete ones were left out.
    let skipped: Int
    /// The fields missing from, or not a string in, at least one of those.
    let missingFields: Set<WorkspaceEntry.Field>
    /// Scrubs every token in the list, a skipped workspace's included.
    let redaction: Redaction

    /// What the user is told about the skipped workspaces: their number and
    /// the names of the missing fields, never a value; nil when none was.
    var skippedLine: String? {
        guard skipped > 0 else { return nil }
        return "Skipped \(skipped == 1 ? "1 workspace" : "\(skipped) workspaces") in which one or more of these was "
            + "missing or not a string: \(ClipboardImport.names(of: missingFields))."
    }
}

/// Reading what the user copied. Every error is a fixed phrase, with at most
/// a number and the names of the fields: nothing read from the
/// clipboard is ever quoted.
enum ClipboardImport {
    /// The workspaces in the first read: a JSON array in which at least one
    /// element is an object with string `id`, `domain`, `name` and `token`
    /// (`user_id` may be missing; other keys are ignored). Incomplete
    /// elements are left out and counted.
    ///
    /// - Throws: `SlackAuthCommandError`, a different one for no text, text
    ///   that is not JSON, JSON that is not an array, an empty array, and an
    ///   array without a complete element.
    static func workspaces(from text: String?) throws -> ClipboardWorkspaces {
        let again = " Nothing was imported; run slack-all auth import again and paste the command into the "
            + "JavaScript console of app.slack.com."
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SlackAuthCommandError("The clipboard holds no text." + again)
        }
        let entries: [WorkspaceEntry]
        do {
            // An element that is null decodes to an entry with nothing in it.
            entries = try JSONDecoder().decode([WorkspaceEntry].self, from: Data(text.utf8))
        } catch DecodingError.dataCorrupted {
            throw SlackAuthCommandError("The text on the clipboard is not JSON, so it is not the workspace list from the "
                + "console command. It may be something you copied earlier: when the command fails in the console, "
                + "the clipboard stays as it was." + again)
        } catch {
            throw SlackAuthCommandError("The clipboard holds text that is JSON but not a list, so it is not the workspace "
                + "list from the console command." + again)
        }
        guard !entries.isEmpty else {
            throw SlackAuthCommandError("The clipboard holds an empty workspace list: no workspace is signed in on app.slack.com." + again)
        }
        let candidates = entries.compactMap(\.candidate)
        let missing = entries.reduce(into: Set<WorkspaceEntry.Field>()) { $0.formUnion($1.missingFields) }
        guard !candidates.isEmpty else {
            throw SlackAuthCommandError("No workspace in the list on the clipboard is complete (\(entries.count) read); "
                + "missing or not a string: \(names(of: missing))." + again)
        }
        return ClipboardWorkspaces(candidates: candidates, skipped: entries.count - candidates.count, missingFields: missing,
                                   redaction: Redaction(secrets: entries.compactMap(\.token)))
    }

    /// `fields` by the names the console command gives them, in its order.
    static func names(of fields: Set<WorkspaceEntry.Field>) -> String {
        WorkspaceEntry.Field.allCases.filter(fields.contains).map(\.rawValue).joined(separator: ", ")
    }

    /// The `d` cookie value in the second read, without surrounding
    /// whitespace or a leading `d=` (in case the whole `name=value` pair was
    /// copied). It must be one or more characters the Keychain write path
    /// accepts; anything else, such as the workspace list still on the
    /// clipboard, throws before any `auth.test`.
    static func cookie(from text: String?) throws -> String {
        var value = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("d=") { value.removeFirst(2) }
        let again = " Nothing was imported; run slack-all auth import again."
        guard !value.isEmpty else {
            throw SlackAuthCommandError("The clipboard holds no d cookie value." + again)
        }
        guard SlackKeychain.acceptsValue(value) else {
            throw SlackAuthCommandError("The clipboard does not hold a d cookie value: it contains characters other than "
                + "A-Z a-z 0-9 - _ . % + / =." + again)
        }
        return value
    }
}
