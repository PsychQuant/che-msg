import XCTest
@testable import TelegramAllLib

/// The check `telegram-all sync install` makes before it installs (PsychQuant/che-msg#62): a fake TDLib, a fake
/// Keychain and a lock in a temporary directory.
final class SyncLoginTests: XCTestCase {
    private final class FakeTDLib: SyncClient, @unchecked Sendable {
        /// What TDLib says after its parameters; the last one stays.
        private var states: [TDLibClient.AuthState]
        private let lock = NSLock()
        private var asked: TelegramAPICredentials?
        private let answer: @Sendable () async throws -> Void
        private(set) var closes = 0
        init(_ states: [TDLibClient.AuthState], answer: @escaping @Sendable () async throws -> Void = {}) {
            self.states = states
            self.answer = answer
        }
        var parameters: TelegramAPICredentials? { lock.withLock { asked } }
        func setParameters(_ credentials: TelegramAPICredentials) async throws {
            lock.withLock { asked = credentials }
            try await answer()
        }
        func getAuthState() -> TDLibClient.AuthState { states.count > 1 ? states.removeFirst() : states[0] }
        func close(timeout: TimeInterval) async -> Bool { closes += 1; return true }
    }

    private struct FakeKeychain: KeychainAPICredentialSource {
        var id: KeychainLookup = .found("22")
        func lookup(_ credential: KeychainAPICredential) async -> KeychainLookup { credential == .id ? id : .found("stored-hash") }
    }

    private struct Unexpected: Error {}
    private var cache: URL!

    override func setUpWithError() throws {
        cache = FileManager.default.temporaryDirectory.appendingPathComponent("sync-login-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: cache) }

    /// nil when the login is complete, otherwise what the check says.
    private func check(_ client: FakeTDLib?, keychain: FakeKeychain = FakeKeychain()) async -> String? {
        do {
            try await SyncLogin.check(lock: TDLibProcessLock(cacheDirectory: cache, log: { _ in }), keychain: keychain,
                                      sleep: { _ in
                                          // Time for the parameters, which are sent on a task of their own.
                                          repeat { try? await Task.sleep(nanoseconds: 1_000_000) } while client?.parameters == nil
                                      }, open: { try client ?? { throw Unexpected() }() },
                                      setParameters: { try await $0.setParameters($1) })
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Another process that holds TDLib, for as long as the returned lock exists.
    private func hold(asPid pid: Int32) -> TDLibProcessLock {
        let lock = TDLibProcessLock(cacheDirectory: cache, pid: pid, log: { _ in })
        XCTAssertEqual(lock.acquire(), .acquired)
        return lock
    }

    private func writeState(authorization: String) throws {
        try SyncStateFile(cacheDirectory: cache).write(
            SyncProcessState(pid: 4242, status: .syncing, tdlibVersion: "1.8.60", tdlibCommit: "cb863c16", userVersion: 14,
                             authorizationState: authorization, connectionState: nil, unsyncedSeconds: 0, updatingSeconds: 0,
                             heartbeatAt: Int64(Date().timeIntervalSince1970)))
    }

    // spectra-scenario: telegram-sync-process / The login check / what the login check says
    func testWhatTheLoginCheckSays() async throws {
        let absent = await check(nil, keychain: FakeKeychain(id: .absent))
        XCTAssertTrue(try XCTUnwrap(absent).contains("TELEGRAM_API_ID"), absent ?? "")

        let holder = hold(asPid: 4242)
        let held = try await XCTUnwrapAsync(await check(nil))
        XCTAssertTrue(held.contains("4242"), held)
        try writeState(authorization: "ready")
        let known = await check(nil)
        XCTAssertNil(known, "the state file says it, and TDLib is not opened")
        try writeState(authorization: "waitingForParameters")
        let unknown = try await XCTUnwrapAsync(await check(nil))
        XCTAssertTrue(unknown.contains("4242"), unknown)
        holder.release()

        let ready = FakeTDLib([.waitingForParameters, .waitingForParameters, .ready])
        let complete = await check(ready)
        XCTAssertNil(complete)
        XCTAssertEqual(ready.parameters, TelegramAPICredentials(apiId: 22, apiHash: "stored-hash"))
        XCTAssertEqual(ready.closes, 1)

        for (state, words) in [(TDLibClient.AuthState.waitingForPhoneNumber, "telegram-all auth-phone"),
                               (.waitingForPassword, "telegram-all auth-phone"),
                               (.waitingForParameters, "did not say")] {
            let client = FakeTDLib([state])
            let said = try await XCTUnwrapAsync(await check(client))
            XCTAssertTrue(said.contains(words), said)
            XCTAssertFalse(said.contains("stored-hash"))
            XCTAssertEqual(client.closes, 1)
        }
        XCTAssertEqual(TDLibProcessLock(cacheDirectory: cache, log: { _ in }).acquire(), .acquired, "the lock is free again")
    }

    // spectra-scenario: telegram-sync-process / Parameters that get no answer / parameters that hang and parameters that are refused
    func testTheLimitCoversTheParameters() async throws {
        let silent = FakeTDLib([.waitingForParameters], answer: { try await Task.sleep(nanoseconds: 60_000_000_000) })
        let start = Date()
        let unknown = try await XCTUnwrapAsync(await check(silent))
        XCTAssertTrue(unknown.contains("did not say within 30 seconds"), unknown)
        XCTAssertLessThan(Date().timeIntervalSince(start), 50, "it does not wait for the answer")
        XCTAssertEqual(silent.closes, 1)

        let refusing = FakeTDLib([.waitingForParameters], answer: { throw TDLibClient.TDError.tdlibError(code: 400, message: "API_ID_INVALID") })
        let refused = try await XCTUnwrapAsync(await check(refusing))
        XCTAssertTrue(refused.contains("API_ID_INVALID"), refused)
        XCTAssertEqual(refusing.closes, 1)
        XCTAssertEqual(TDLibProcessLock(cacheDirectory: cache, log: { _ in }).acquire(), .acquired, "the lock is free again")
    }

    private func XCTUnwrapAsync(_ value: String?) async throws -> String { try XCTUnwrap(value) }
}
