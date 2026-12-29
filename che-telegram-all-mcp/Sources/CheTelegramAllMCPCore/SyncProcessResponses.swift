import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

/// What the server says while the resident sync process holds TDLib (PsychQuant/che-msg#62).

/// The process that holds TDLib, for messages. `syncProcess` is its state when it is the sync process.
internal struct TDLibHolder: CustomStringConvertible {
    let pid: Int32?
    let syncProcess: SyncProcessState?

    var description: String {
        guard let pid else { return "another process" }
        return syncProcess == nil ? "another process (PID \(pid))" : "the sync process (PID \(pid))"
    }

    /// How the holder releases TDLib.
    var releaseHint: String { syncProcess == nil ? TDLibProcessLock.holderReleaseHint : SyncHolder.releaseHint }
}

extension SyncProcessState {
    /// What the server knows of its own TDLib, here for that of the sync process.
    var sync: TDLibSyncState.Snapshot {
        TDLibSyncState.Snapshot(connectionState: connectionState, isSynced: connectionState == TDLibSyncState.readyState,
                                unsyncedSeconds: unsyncedSeconds, updatingSeconds: updatingSeconds)
    }
}

/// The line of the source note that says how current the sync process is.
internal func syncProcessLine(_ state: SyncProcessState, now: Date) -> String {
    let age = state.heartbeatAge(now: now)
    guard state.seemsToRun(now: now) else {
        return "sync process: it does not seem to run (last heartbeat \(age) s ago), "
            + "so messages sent since then can be missing"
    }
    let line = "sync process: heartbeat \(age) s ago, \(state.connectionState ?? "no connection state reported yet")"
    return state.connectionState == TDLibSyncState.readyState ? line : line + ", not synced for \(state.unsyncedSeconds) s"
}

/// `auth_status` from the state file, so that nothing is opened (telegram-auth-coordination). The fields are the
/// ones the server answers for its own TDLib, and `sync_process`.
internal func authStatusResult(syncProcess: SyncProcessState, now: Date = Date()) -> CallTool.Result {
    let state = syncProcess.authorizationState.flatMap(TDLibClient.AuthState.init) ?? .waitingForParameters
    let sync = syncProcess.sync
    let stalled = state == .ready && sync.isStalled()
    return authStatusResult(payload: [
        "keychain_lookup": NSNull(),
        "state": state.rawValue,
        "next_step": nextStep(syncProcess, state: state, stalled: stalled, now: now) ?? NSNull(),
        "last_error": NSNull(),
        "connection_state": sync.connectionState ?? NSNull(),
        "unsynced_seconds": sync.unsyncedSeconds,
        "sync_stalled": stalled,
        "sync_process": [
            "pid": NSNumber(value: syncProcess.pid),
            "status": syncProcess.status.rawValue,
            "heartbeat_age_seconds": syncProcess.heartbeatAge(now: now),
            "running": syncProcess.seemsToRun(now: now),
        ] as [String: Any],
    ])
}

/// Every tool that changes the login needs TDLib, which the sync process holds, so each hint starts with what has
/// to happen to that process.
private func nextStep(_ process: SyncProcessState, state: TDLibClient.AuthState, stalled: Bool, now: Date) -> [String: Any]? {
    guard process.seemsToRun(now: now) else {
        return askAgain("The sync process (PID \(process.pid)) holds TDLib and has not updated its state for "
            + "\(process.heartbeatAge(now: now)) s, so it does not seem to run properly. "
            + "Do not end it yourself: ask the user to end it and start it again.")
    }
    if process.status == .needsLogin {
        return authStatusNextStep(state: state).map {
            after("The sync process is about to release TDLib because it is not logged in; wait a few seconds. ", $0)
        }
    }
    guard state == .ready else {
        return askAgain("The sync process is opening or closing TDLib; call auth_status again in a few seconds.")
    }
    guard stalled else { return nil }
    return after("The sync process (PID \(process.pid)) has to be ended first, because logout needs TDLib. ",
                 stalledNextStep(updatingSeconds: process.updatingSeconds))
}

private func askAgain(_ hint: String) -> [String: Any] {
    ["tool": "auth_status", "required_args": [String](), "hint": hint]
}

private func after(_ sentence: String, _ step: [String: Any]) -> [String: Any] {
    step.merging(["hint": sentence + (step["hint"] as? String ?? "")]) { $1 }
}
