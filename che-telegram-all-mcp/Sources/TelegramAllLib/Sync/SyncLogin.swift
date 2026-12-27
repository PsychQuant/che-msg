import Foundation

/// Whether the sync process could work once launchd runs it (PsychQuant/che-msg#62): it never logs in, and it has
/// no environment variables. `telegram-all sync install` asks this before it installs anything.
public enum SyncLogin {
    static let howTo = "Log in with telegram-all auth-phone and auth-code, or with auth_run in a Claude Code session."

    /// The login is not complete, or nobody can tell.
    struct Incomplete: LocalizedError, Equatable {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = "nothing was installed: \(reason)" }
    }

    /// How long TDLib may take to say whether it is logged in.
    static let timeout: TimeInterval = 30

    /// Throws when the API credentials are not in the Keychain, or TDLib is not logged in. While the sync process
    /// holds TDLib its state file answers; otherwise TDLib is opened for a moment, under the lock. `open` must create
    /// a client that sends nothing on its own.
    static func check<Client: SyncClient>(
        lock: TDLibProcessLock, keychain: KeychainAPICredentialSource, sleep: (TimeInterval) async -> Void,
        open: () async throws -> Client,
        setParameters: @escaping @Sendable (Client, TelegramAPICredentials) async throws -> Void
    ) async throws {
        let credentials: TelegramAPICredentials
        do {
            credentials = try await TelegramAPICredentials.find(environment: [:], keychain: keychain)
        } catch let missing as TelegramAPICredentials.Missing {
            throw Incomplete("\(missing.credential.rawValue) in the Keychain (account \(SecurityCLICredentialSource.account)) "
                + "\(missing.reason). A process that launchd starts has no environment variables, so it needs both API credentials there.")
        }
        if let running = SyncHolder(cacheDirectory: lock.cacheDirectory).current(), running.authorizationState == "ready" { return }
        do {
            let state = try await TDLibCommandSession.run(lock: lock, open: open) { client in
                nonisolated(unsafe) let client = client
                return try await settledState(of: client, sleep: sleep) { try await setParameters(client, credentials) }
            }
            switch state {
            case .ready: return
            case .waitingForParameters, .closing, .closed:
                throw Incomplete("TDLib did not say within \(Int(timeout)) seconds whether it is logged in. Try again.")
            case .waitingForPhoneNumber, .waitingForCode, .waitingForPassword:
                throw Incomplete("TDLib is not logged in, and the sync process never logs in. " + howTo)
            }
        } catch let held as TDLibCommandSession.Held {
            throw Incomplete("the login could not be checked. " + held.message)
        } catch is TDLibCommandSession.NotClosed {
            throw Incomplete("TDLib did not close after the login was checked. Try again.")
        }
    }

    /// The state once TDLib has left the ones it passes through while it opens, or the last one after `timeout`,
    /// which begins before the parameters are sent: TDLib may never answer those either.
    private static func settledState<Client: SyncClient>(
        of client: Client, sleep: (TimeInterval) async -> Void, setParameters: @escaping @Sendable () async throws -> Void
    ) async throws -> TDLibClient.AuthState {
        let refusal = Refusal()
        let setting = Task { do { try await setParameters() } catch { refusal.error = error } }
        defer { setting.cancel() }
        var waited: TimeInterval = 0
        while true {
            if let error = refusal.error { throw error }
            let state = client.getAuthState()
            guard state == .waitingForParameters, waited < timeout else { return state }
            await sleep(0.2)
            waited += 0.2
        }
    }

    /// Why TDLib did not take its parameters.
    private final class Refusal: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Error?
        var error: Error? {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }
}
