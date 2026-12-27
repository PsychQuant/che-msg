import Foundation

extension SyncAgent {
    /// What `telegram-all sync status` prints: the agent, the state file (`state`) and the recorded holder of the
    /// TDLib lock. It opens nothing and changes nothing.
    public func status(state: SyncProcessState?, holder: Int32?, now: Date = Date()) -> [String] {
        let isLoaded = Result { try self.isLoaded() }
        return ["agent: " + agentLine(isLoaded),
                "sync process: " + processLine(state, holder, isLoaded: (try? isLoaded.get()) ?? false, now: now),
                "TDLib: " + holderLine(state, holder)]
    }

    private func agentLine(_ isLoaded: Result<Bool, Error>) -> String {
        switch (installed(), isLoaded) {
        case (.foreign, _): return "not installed; telegram-all sync install did not write \(file.path)"
        case (_, .failure(let error)): return "unknown: \(error.localizedDescription)"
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

    /// The state file is written only by a process that holds TDLib, so it does not say that the process waits for
    /// another one: the lock and launchd do, which keeps a loaded agent running.
    private func processLine(_ state: SyncProcessState?, _ holder: Int32?, isLoaded: Bool, now: Date) -> String {
        if isLoaded, let holder, holder != state?.pid { return "waiting until process \(holder) has released TDLib" }
        guard let state else { return "no state file, so it has not held TDLib yet" }
        let heartbeat = "last heartbeat \(state.heartbeatAge(now: now)) s ago"
        let line = "(PID \(state.pid)), \(heartbeat)"
        switch state.status {
        case .stopped: return "stopped, \(heartbeat)"
        case .syncing where state.seemsToRun(now: now):
            let connection = state.connectionState ?? "no connection state yet"
            return "syncing \(line), \(connection)" + (state.unsyncedSeconds > 0 ? ", not synced for \(state.unsyncedSeconds) s" : "")
        // It writes its next one when it opens TDLib again.
        case .needsLogin where state.heartbeatAge(now: now) <= Self.longestLoginWait:
            return "a login is needed, or TDLib could not be opened \(line). \(log.path) says which. \(SyncLogin.howTo) "
                + "The sync process tries again 5 minutes after it released TDLib."
        case .syncing, .needsLogin: return "does not seem to run \(line)"
        }
    }

    private static let longestLoginWait = Int(SyncProcess<TDLibClient>.loginRetry) + SyncProcessState.staleAfterSeconds

    private func holderLine(_ state: SyncProcessState?, _ holder: Int32?) -> String {
        guard let holder else { return "no process is recorded as its holder" }
        return holder == state?.pid ? "held by the sync process (PID \(holder))" : "held by process \(holder)"
    }
}
