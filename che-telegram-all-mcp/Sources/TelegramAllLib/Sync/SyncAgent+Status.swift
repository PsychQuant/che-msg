import Foundation

extension SyncAgent {
    /// What `telegram-all sync status` prints: the agent, the state file (`state`) and the recorded holder of the
    /// TDLib lock. It opens nothing and changes nothing.
    public func status(state: SyncProcessState?, holder: Int32?, now: Date = Date()) -> [String] {
        ["agent: " + agentLine(), "sync process: " + processLine(state, now: now), "TDLib: " + holderLine(state, holder)]
    }

    private func agentLine() -> String {
        // launchctl itself could not be run: say so instead of guessing.
        let isLoaded = Result { try self.isLoaded() }
        switch (installed(), isLoaded) {
        case (.foreign, _): return "not installed; telegram-all sync install did not write \(file.path)"
        case (_, .failure(let error)): return "unknown, because launchctl could not be run: \(error.localizedDescription)"
        case (.nothing, .success(false)): return "not installed"
        case (.nothing, .success(true)):
            return "not installed, but launchd still has it loaded; telegram-all sync uninstall unloads it"
        case (.ours(let executable), .success(let isLoaded)):
            let line = isLoaded ? "installed, loaded" : "installed, not loaded until the next login or telegram-all sync install"
            let isThere = FileManager.default.fileExists(atPath: executable)
            return "\(line); it runs \(executable)"
                + (isThere ? "" : ", which is no longer there: run sync install again with the telegram-all you use")
        }
    }

    private func processLine(_ state: SyncProcessState?, now: Date) -> String {
        guard let state else { return "no state file, so it has not run yet" }
        let heartbeat = "last heartbeat \(state.heartbeatAge(now: now)) s ago"
        if state.status == .stopped { return "stopped, \(heartbeat)" }
        guard state.seemsToRun(now: now) else { return "does not seem to run (PID \(state.pid)), \(heartbeat)" }
        let what: String
        switch state.status {
        case .syncing: what = "syncing"
        case .waiting: what = "waiting until another process has released TDLib"
        case .needsLogin, .stopped: what = "a login is needed, or TDLib could not be opened"
        }
        let line = "\(what) (PID \(state.pid)), \(heartbeat)"
        switch state.status {
        case .syncing:
            let connection = state.connectionState ?? "no connection state yet"
            return "\(line), \(connection)" + (state.unsyncedSeconds > 0 ? ", not synced for \(state.unsyncedSeconds) s" : "")
        case .needsLogin:
            return "\(line). \(log.path) says which. \(SyncLogin.howTo) The sync process tries again every 5 minutes."
        case .waiting, .stopped: return line
        }
    }

    private func holderLine(_ state: SyncProcessState?, _ holder: Int32?) -> String {
        guard let holder else { return "no process is recorded as its holder" }
        return holder == state?.pid ? "held by the sync process (PID \(holder))" : "held by process \(holder)"
    }
}
