import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

/// Responses while another process holds TDLib (PsychQuant/che-msg#58). Each
/// error is `isError: true` with one JSON text item carrying a `type` field.

/// The tools the local reader answers while another process holds TDLib.
internal let localReaderTools: Set<String> = [
    "get_chats", "search_chats", "get_chat_history", "search_messages", "dump_chat_to_markdown",
    "archive_chat_to_markdown",
]

/// Read tools the local reader does not answer; every other tool needs TDLib. The sync process answers them (#216).
internal let localReaderUnsupportedTools: Set<String> = [
    "get_me", "get_user", "get_contacts", "get_chat", "get_chat_members",
]

/// `{"type":"tdlib_in_use","lock_holder_pid":<int or null>,"message":...}`
/// `notTaken` is why the sync process, when it is the holder, did not run the tool for the server (#62).
internal func tdlibInUseResult(holder: TDLibHolder, notTaken: String? = nil) -> CallTool.Result {
    jsonErrorResult([
        "type": "tdlib_in_use",
        "lock_holder_pid": holder.pid.map { NSNumber(value: $0) } ?? NSNull(),
        "message": "TDLib is in use by \(holder), so this tool cannot run now. "
            + (notTaken.map { notTakenSentence($0) + " " } ?? "") + holder.releaseHint,
    ])
}

/// `{"type":"local_reader_unsupported","tool":<name>,"message":...}`
/// `notTaken` as in `tdlibInUseResult`.
internal func localReaderUnsupportedResult(tool: String, holder: TDLibHolder, notTaken: String? = nil) -> CallTool.Result {
    jsonErrorResult([
        "type": "local_reader_unsupported",
        "tool": tool,
        "message": "\(tool) needs TDLib, which is in use by \(holder). " + (notTaken.map { notTakenSentence($0) + " " } ?? "")
            + "While another "
            + "process holds TDLib, only \(localReaderTools.sorted().joined(separator: ", ")) are answered "
            + "from its local cache." + (holder.syncProcess == nil ? "" : " " + holder.releaseHint),
    ])
}

/// `{"type":"local_reader_unavailable","reason":<reason>,"message":...}`
internal func localReaderUnavailableResult(_ error: LocalReaderError, holder: TDLibHolder) -> CallTool.Result {
    jsonErrorResult([
        "type": "local_reader_unavailable",
        "reason": error.reason,
        "message": "TDLib is in use by \(holder) and its local cache cannot be read: "
            + error.description,
    ])
}

/// The second content item of a reader result: where the result came from,
/// how many records could not be decoded, and how recent the cache is for
/// each chat the result covers. `syncProcess` is the holder's state when it is
/// the sync process: then one line says how current that process is, and `notTaken`
/// why it did not run an archive itself (#62).
internal func localCacheNote(holderPid: Int32?, syncProcess: SyncProcessState? = nil, notTaken: String? = nil, result: LocalTDLibReader.Result,
                             timeZone: TimeZone = .current, now: Date = Date()) -> String {
    let holder = TDLibHolder(pid: holderPid, syncProcess: syncProcess)
    let day = DateFormatter()
    day.locale = Locale(identifier: "en_US_POSIX")
    day.dateFormat = "yyyy-MM-dd"
    day.timeZone = timeZone
    var lines = [
        "source: local-cache",
        "TDLib is in use by \(holder), so this result was read from its local cache, not from Telegram.",
        "undecodable records: \(result.undecodableCount)",
    ]
    if let syncProcess { lines.insert(syncProcessLine(syncProcess, now: now), at: 2) }
    if let notTaken { lines.insert(notTakenSentence(notTaken), at: 2) }
    for chat in result.freshness {
        switch chat.newest {
        case .date(let unix):
            lines.append("chat \(chat.chatId): newest cached message \(day.string(from: Date(timeIntervalSince1970: TimeInterval(unix))))")
        case .noMessages:
            lines.append("chat \(chat.chatId): no cached messages")
        case .undated:
            lines.append("chat \(chat.chatId): cached messages have no readable date")
        }
    }
    lines.append("The cache holds only messages TDLib has loaded, so newer messages can exist on Telegram.")
    lines.append("It does not say which messages are replies, so a message here can be one.")
    return lines.joined(separator: "\n")
}

internal func jsonErrorResult(_ payload: [String: Any]) -> CallTool.Result {
    let data = (try? JSONOutput.data(payload)) ?? Data()
    return CallTool.Result(content: [.text(String(decoding: data, as: UTF8.self))],
                           isError: true)
}
