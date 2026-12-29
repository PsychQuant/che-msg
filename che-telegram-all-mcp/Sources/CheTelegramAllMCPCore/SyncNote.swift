import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

// MARK: - Sync note (PsychQuant/che-msg#63)

/// The read tools: only their answers can be stale, so only they carry the
/// sync note. Authentication tools, `logout` and tools that change data never
/// do (their JSON stays a single item; "messages can be absent" means nothing
/// for a write).
internal let syncNoteTools: Set<String> = [
    "get_chats", "search_chats", "get_chat_history", "search_messages", "dump_chat_to_markdown",
    "get_me", "get_user", "get_contacts", "get_chat", "get_chat_members",
]

internal func shouldAttachSyncNote(tool: String) -> Bool { syncNoteTools.contains(tool) }

/// The second text item of a read-tool answer while TDLib is not synced with
/// Telegram, or nil when it is. Same convention as `localCacheNote`: a
/// machine-readable first line, then prose for the reader.
///
/// Without a network the note says so. A session Telegram has invalidated
/// keeps TDLib `ready` and updating forever, so past the stall threshold the
/// note names that likely cause and the remedy — after asking the user, as
/// `logout` resets the local session and a new login needs a code. `syncProcess` is the PID of the sync process when
/// it gave the answer: it holds the TDLib that `logout` needs (#216).
internal func syncNote(_ state: TDLibSyncState.Snapshot, syncProcess: Int32? = nil) -> String? {
    guard !state.isSynced else { return nil }
    let connection = state.connectionState ?? "no connection state reported yet"
    var lines = [
        "sync: not-synced",
        "TDLib has not finished syncing with Telegram (\(connection); not synced for \(state.unsyncedSeconds) s).",
        "Messages and changes newer than what TDLib last received can be absent from this result.",
    ]
    if state.connectionState == "connectionStateWaitingForNetwork"
        || state.connectionState == "connectionStateConnectingToProxy" {
        lines.append("TDLib reports no connection to Telegram: check the network or proxy.")
    }
    if state.isStalled() {
        lines.append("Updating for \(state.updatingSeconds) s without finishing: a session invalidated by Telegram "
                     + "(for example, the same session used in two places at once) is the likely cause. "
                     + "To recover, ask the user first; then call logout (it resets the local session) and log in again with auth_run."
                     + (syncProcess.map { " The sync process (PID \($0)) has to be ended first, because logout needs TDLib." } ?? ""))
    }
    return lines.joined(separator: "\n")
}

/// Adds the sync note to a successful read-tool answer, as its second item, while
/// authorization is ready and TDLib is not synced; returns every other result unchanged.
internal func withSyncNote(_ result: CallTool.Result, tool: String, authReady: Bool,
                           snapshot: TDLibSyncState.Snapshot, syncProcess: Int32? = nil) -> CallTool.Result {
    guard result.isError != true, authReady, shouldAttachSyncNote(tool: tool),
          let note = syncNote(snapshot, syncProcess: syncProcess) else { return result }
    return CallTool.Result(content: result.content.prefix(1) + [.text(note)]
                           + result.content.dropFirst(), isError: result.isError)
}

/// The result of `search_chats` in TDLib mode: the chats and, when the search is incomplete, a note that
/// says why (#100). An empty answer without it would read as "there is no such chat". `cacheNote` comes after.
internal func chatSearchResult(_ answer: ChatSearchAnswer, cacheNote: String? = nil) -> CallTool.Result {
    let note = answer.incomplete.map {
        "search: incomplete\nTDLib found no chat for this query, and the server's own search of the private chats by name "
            + "stopped early: \($0). Chats can be missing from this result; try again later."
    }
    return CallTool.Result(content: ([answer.json] + [note, cacheNote].compactMap { $0 }).map { .text($0) },
                           isError: false)
}
