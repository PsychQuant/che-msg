import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

/// The tools that the resident sync process runs with its TDLib while it holds it: `archive_chat_to_markdown` and
/// `download_message_media` (telegram-chat-archive, "The sync process archives for the server"; PsychQuant/che-msg#62)
/// and those that are a `TelegramCall` (telegram-tdlib-lifecycle, "Calls handed to the sync process"; #216).

internal enum SyncHandOver {
    /// What the tool returns.
    case done(CallTool.Result)
    /// The sync process did not run it, for this reason: the tool does what it does while any other process holds
    /// TDLib, and says so.
    case notTaken(String)
}

/// The request for the sync process, nil for every other tool. Throws the error of an argument that breaks a rule, and
/// of a file that may not be sent. The paths go over as they were given: the sync process looks at them again.
internal func syncRequest(tool: String, arguments args: [String: Value]) throws -> SyncRequest? {
    switch tool {
    case "archive_chat_to_markdown":
        return .archive(try parseArchiveChatArgs(args))
    case "download_message_media":
        let parsed = try parseDownloadMediaArgs(args)
        return .media(chatId: parsed.chatId, messageId: parsed.messageId, outputDir: parsed.outputDir)
    default:
        guard let call = try telegramCall(tool: tool, arguments: args) else { return nil }
        try call.checkedFiles()
        return .call(call)
    }
}

internal func handOver(_ request: SyncRequest, to process: SyncProcessState, at socket: SyncSocket,
                       now: Date = Date()) async -> SyncHandOver {
    guard process.seemsToRun(now: now) else {
        return .notTaken("it does not seem to run (last heartbeat \(process.heartbeatAge(now: now)) s ago)")
    }
    switch await SyncRelayClient.ask(request, at: socket) {
    case .notTaken(let reason):
        guard reason.contains(SyncRequest.unknownKind) else { return .notTaken(reason) }
        return .notTaken(reason + "; it is older than this server, so ask the user to update telegram-all and run "
            + "telegram-all sync install again")
    case .lost: return .done(syncProcessUnavailableResult(pid: process.pid, request: request))
    case .answered(.result(let json)): return .done(CallTool.Result(content: [.text(json)], isError: false))
    case .answered(.tdlibError(let code, let message, let hint)):
        return .done(tdlibErrorResult(code: code, message: message, hint: hint.map { _ in unknownChatHint }))
    case .answered(.failure(let message)): return .done(errorResultFromParse(HandlerArgError(message: message)))
    case .answered(.refused(let reason)): return .notTaken(reason)
    }
}

/// In the description of each tool that changes something and can be handed over.
internal let lostAnswerMeans = "Error type sync_process_unavailable: it may have been done, so look at the chat before repeating it."

/// For the source note and for `tdlib_in_use`.
internal func notTakenSentence(_ reason: String) -> String { "The sync process did not run this: \(reason)." }

/// Instead of the hint of `TDError.unknownChat`, whose next step, `get_chats`, does not reach the TDLib of the sync
/// process.
private let unknownChatHint = "TDLib has no information about this chat, so it could not load the chat by its id. While the "
    + "sync process holds TDLib, get_chats reads the local cache and does not load the chat. " + SyncHolder.releaseHint
    + " While it is ended, call get_chats with a limit large enough to reach this chat."

/// `{"type":"sync_process_unavailable","lock_holder_pid":<int>,"message":...}`
/// Only a request that can be repeated without harm is said to be so.
private func syncProcessUnavailableResult(pid: Int32, request: SyncRequest) -> CallTool.Result {
    let outcome: String
    switch request {
    case .archive, .media:
        outcome = "The request can still be running or have written files. Running it again is safe: files are replaced, not "
            + "added to."
    case .call(let call) where call.changesTelegram:
        outcome = "It may have been done, in whole or in part, or may still be done later. Check the chat before repeating it."
    case .call:
        outcome = "It changes nothing, so it can be repeated."
    }
    return jsonErrorResult([
        "type": "sync_process_unavailable",
        "lock_holder_pid": NSNumber(value: pid),
        "message": "The sync process (PID \(pid)) took the request, but the connection to it ended without an answer. \(outcome) "
            + "If auth_status shows that the sync process no longer runs, ask the user to start it again.",
    ])
}
