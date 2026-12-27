import Foundation

extension SyncProcess where Client == TDLibClient {
    /// The sync process of this account: the real lock, TDLib and API credentials.
    public static func resident(log: @escaping @Sendable (String) -> Void) -> SyncProcess<TDLibClient> {
        let syncState = TDLibSyncState()
        let userVersion = LatestUserVersion()
        return SyncProcess(lock: TDLibProcessLock(), syncState: syncState, userVersion: { userVersion.read() }, log: log,
                           archive: { client, request in
                               try await request.result(archiver: .tdlib(client, isSynced: { syncState.snapshot.isSynced }),
                                                        downloader: client)
                           }) {
            let credentials = try await TelegramAPICredentials.find(environment: ProcessInfo.processInfo.environment,
                                                                   keychain: SecurityCLICredentialSource())
            // Before TDLib opens: see TDLibUserVersion.
            userVersion.prepare(TDLibUserVersion(directory: TDLibClient.databaseDirectory))
            let client = try await TDLibClient(syncState: syncState, credentials: NoKeychainCredentialSource(), autoFire: false)
            // Not awaited, so that the loop writes heartbeats and can be ended meanwhile. After a refusal the client
            // stays in waitingForParameters, and the loop closes it before it releases the lock.
            Task {
                do {
                    try await client.setParameters(apiId: credentials.apiId, apiHash: credentials.apiHash)
                } catch {
                    log("telegram-all sync: TDLib did not accept its parameters: \(error.localizedDescription)")
                }
            }
            return client
        }
    }
}

/// The user version source of the TDLib opened last.
private final class LatestUserVersion: @unchecked Sendable {
    private let lock = NSLock()
    private var source: TDLibUserVersion?

    func prepare(_ source: TDLibUserVersion) { lock.withLock { self.source = source } }
    func read() -> Int? { lock.withLock { source }?.read() }
}
