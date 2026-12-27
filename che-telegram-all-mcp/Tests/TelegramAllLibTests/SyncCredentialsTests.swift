import XCTest
@testable import TelegramAllLib

/// Where the sync process takes the Telegram API credentials from (PsychQuant/che-msg#62). The Keychain is a
/// fake, or a fake executable in place of `security`.
final class SyncCredentialsTests: XCTestCase {
    private final class FakeKeychain: KeychainAPICredentialSource, @unchecked Sendable {
        private let answers: [KeychainAPICredential: KeychainLookup]
        private let lock = NSLock()
        private var asked: [KeychainAPICredential] = []
        init(id: KeychainLookup = .absent, hash: KeychainLookup = .absent) { answers = [.id: id, .hash: hash] }
        var lookups: [KeychainAPICredential] { lock.withLock { asked } }
        func lookup(_ credential: KeychainAPICredential) async -> KeychainLookup {
            lock.withLock { asked.append(credential) }
            return answers[credential] ?? .absent
        }
    }

    // spectra-scenario: telegram-sync-process / Started without the variables / where the credentials come from
    func testWhereTheCredentialsComeFrom() async throws {
        let stored = (id: KeychainLookup.found("22"), hash: KeychainLookup.found("stored-hash"))
        let id = "TELEGRAM_API_ID", hash = "TELEGRAM_API_HASH"
        let found: [(environment: [String: String], keychain: FakeKeychain, expected: TelegramAPICredentials, asked: Bool)] = [
            ([id: "11", hash: "env-hash"], FakeKeychain(id: stored.id, hash: stored.hash), .init(apiId: 11, apiHash: "env-hash"), false),
            ([:], FakeKeychain(id: stored.id, hash: stored.hash), .init(apiId: 22, apiHash: "stored-hash"), true),
            ([id: "11"], FakeKeychain(id: stored.id, hash: stored.hash), .init(apiId: 22, apiHash: "stored-hash"), true),
            ([id: "abc", hash: "env-hash"], FakeKeychain(id: stored.id, hash: stored.hash), .init(apiId: 22, apiHash: "stored-hash"), true),
            // An exported but empty variable is no value.
            ([id: "11", hash: ""], FakeKeychain(id: stored.id, hash: stored.hash), .init(apiId: 22, apiHash: "stored-hash"), true),
        ]
        for (index, row) in found.enumerated() {
            let credentials = try await TelegramAPICredentials.find(environment: row.environment, keychain: row.keychain)
            XCTAssertEqual(credentials, row.expected, "row \(index)")
            XCTAssertEqual(row.keychain.lookups, row.asked ? [.id, .hash] : [], "row \(index)")
        }

        let missing: [(FakeKeychain, [String])] = [
            (FakeKeychain(hash: stored.hash), [id, "not stored"]),
            (FakeKeychain(id: stored.id, hash: .timedOut), [hash, "did not answer"]),
            (FakeKeychain(id: .unavailable(exitStatus: 36), hash: stored.hash), [id, "could not be read"]),
            (FakeKeychain(id: .found("abc-secret"), hash: stored.hash), [id, "not a number"]),
        ]
        for (keychain, parts) in missing {
            do {
                _ = try await TelegramAPICredentials.find(environment: [:], keychain: keychain)
                XCTFail("expected an error about \(parts)")
            } catch {
                for part in parts { XCTAssertTrue(error.localizedDescription.contains(part), error.localizedDescription) }
                XCTAssertFalse(error.localizedDescription.contains("abc-secret"), "the value is never shown")
            }
        }
    }

    func testTheHashIsNeverShown() {
        let credentials = TelegramAPICredentials(apiId: 11, apiHash: "env-hash")
        XCTAssertFalse("\(credentials)".contains("env-hash"))
        XCTAssertFalse(String(reflecting: credentials).contains("env-hash"))
    }

    /// The items the plugin README sets up, under the rules of every other lookup.
    func testTheKeychainItemsOfTheAPICredentials() async throws {
        XCTAssertEqual(KeychainAPICredential.allCases.map(\.rawValue), ["TELEGRAM_API_ID", "TELEGRAM_API_HASH"])
        let directory = try SyncFixture.directory(for: self)
        let fake = directory.appendingPathComponent("security")
        try Data("#!/bin/sh\necho \"password: \\\"$5\\\"\" >&2\n".utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        let source = SecurityCLICredentialSource(executable: fake, diagnostics: { _ in })
        let lookup = await source.lookup(KeychainAPICredential.hash)
        XCTAssertEqual(lookup, .found("TELEGRAM_API_HASH"), "the service name is the fifth argument")
    }
}
