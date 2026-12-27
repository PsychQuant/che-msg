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
        case (.foreign, let isLoaded):
            let line = "not installed; telegram-all sync install did not write \(file.path) as it is"
            switch isLoaded {
            case .success(true): return line + ", and launchd has the job loaded"
            case .success(false): return line + ", and launchd does not have the job loaded"
            case .failure(let error): return line + "; \(error.localizedDescription)"
            }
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
    /// another one: the lock and launchd do, which keeps a loaded agent running. A record whose process does not hold
    /// TDLib says what that process did last, and not that it still runs.
    private func processLine(_ state: SyncProcessState?, _ holder: Int32?, isLoaded: Bool, now: Date) -> String {
        if isLoaded, let holder, holder != state?.pid {
            return "waiting until process \(holder) has released TDLib"
                + (state.map { "; " + lastRecorded + recorded($0, now: now) } ?? "")
        }
        guard let state else { return "no state file, so it has not held TDLib yet" }
        let holds = holder == state.pid
        // While it waits for a login it writes nothing until it opens TDLib again.
        let isFresh = state.status == .stopped || state.heartbeatAge(now: now) <= (state.status == .needsLogin ? Self.longestLoginWait
            : SyncProcessState.staleAfterSeconds)
        let line = (isFresh ? "" : "does not seem to run; ") + (holds ? "" : lastRecorded) + recorded(state, now: now)
        // Only a process that runs, or that launchd starts again, tries again.
        guard state.status == .needsLogin, isFresh else { return line }
        return line + ". \(log.path) says which. \(SyncLogin.howTo)"
            + (holds || isLoaded ? " The sync process tries again 5 minutes after it released TDLib." : "")
    }

    private var lastRecorded: String { "last recorded state: " }

    private func recorded(_ state: SyncProcessState, now: Date) -> String {
        did(state) + " (PID \(state.pid)), last heartbeat \(state.heartbeatAge(now: now)) s ago"
    }

    private func did(_ state: SyncProcessState) -> String {
        switch state.status {
        case .stopped: return "stopped"
        case .needsLogin: return "a login is needed, or TDLib could not be opened"
        case .syncing:
            return "syncing, " + (state.connectionState ?? "no connection state yet")
                + (state.unsyncedSeconds > 0 ? ", not synced for \(state.unsyncedSeconds) s" : "")
        }
    }

    private static let longestLoginWait = Int(SyncProcess<TDLibClient>.loginRetry) + SyncProcessState.staleAfterSeconds

    private func holderLine(_ state: SyncProcessState?, _ holder: Int32?) -> String {
        guard let holder else { return "no process is recorded as its holder" }
        return holder == state?.pid ? "held by the sync process (PID \(holder))" : "held by process \(holder)"
    }
}
