import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

/// `archive_chat_to_markdown` and `download_message_media` while the resident sync process holds TDLib: it runs
/// them with its TDLib (telegram-chat-archive, "The sync process archives for the server"; PsychQuant/che-msg#62).

internal enum SyncHandOver {
    /// What the tool returns.
    case done(CallTool.Result)
    /// The sync process did not run it, for this reason: the tool does what it does while any other process holds
    /// TDLib, and says so.
    case notTaken(String)
}

/// The request for the sync process, nil for every other tool. Throws the error of an argument that breaks a rule.
internal func syncRequest(tool: String, arguments args: [String: Value]) throws -> SyncRequest? {
    switch tool {
    case "archive_chat_to_markdown":
        return .archive(try parseArchiveChatArgs(args))
    case "download_message_media":
        let parsed = try parseDownloadMediaArgs(args)
        return .media(chatId: parsed.chatId, messageId: parsed.messageId, outputDir: parsed.outputDir)
    default:
        return nil
    }
}

internal func handOver(_ request: SyncRequest, to process: SyncProcessState, at socket: SyncSocket,
                       now: Date = Date()) async -> SyncHandOver {
    guard process.seemsToRun(now: now) else {
        return .notTaken("it does not seem to run (last heartbeat \(process.heartbeatAge(now: now)) s ago)")
    }
    switch await SyncRelayClient.ask(request, at: socket) {
    case .notTaken(let reason): return .notTaken(reason)
    case .lost: return .done(syncProcessUnavailableResult(pid: process.pid))
    case .answered(.result(let json)): return .done(CallTool.Result(content: [.text(json)], isError: false))
    case .answered(.tdlibError(let code, let message, let hint)):
        return .done(tdlibErrorResult(code: code, message: message, hint: hint))
    case .answered(.failure(let message)): return .done(errorResultFromParse(HandlerArgError(message: message)))
    case .answered(.refused(let reason)): return .notTaken(reason)
    }
}

/// For the source note and for `tdlib_in_use`.
internal func notTakenSentence(_ reason: String) -> String { "The sync process did not run this: \(reason)." }

/// `{"type":"sync_process_unavailable","lock_holder_pid":<int>,"message":...}`
private func syncProcessUnavailableResult(pid: Int32) -> CallTool.Result {
    jsonErrorResult([
        "type": "sync_process_unavailable",
        "lock_holder_pid": NSNumber(value: pid),
        "message": "The sync process (PID \(pid)) took the request, but the connection to it ended without an answer. The "
            + "request can still be running or have written files. Running it again is safe: files are replaced, not added "
            + "to. If auth_status shows that the sync process no longer runs, ask the user to start it again.",
    ])
}
