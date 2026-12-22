import Foundation
import Testing
@testable import SlackWebLib

/// spec: slack-credentials — "A token and its cookie are stored as a pair":
/// what `SlackCredentialStore.save` leaves in the Keychain when it cannot
/// finish. An in-memory Keychain stands in.
@Suite("Saving a token and its cookie as a pair")
struct CredentialPairTests {
    static let tokenItem = "SLACK_TOKEN_T01"
    static let cookieItem = "SLACK_COOKIE_T01"
    static let earlier = SlackCredential(teamID: "T01", token: "xoxc-fake-earlier", cookie: "xoxd-fake-earlier")
    static let new = SlackCredential(teamID: "T01", token: "xoxc-fake-new", cookie: "xoxd-fake-new")
    static let tokenFailure = SlackKeychainWriteError.failed(service: tokenItem, reason: "security -i exited with status 1")
    static let cookieFailure = SlackKeychainWriteError.failed(service: cookieItem, reason: "security -i exited with status 1")

    /// A Keychain holding the earlier pair.
    static func withEarlierPair() -> FakeKeychain {
        FakeKeychain([tokenItem: .found(earlier.token), cookieItem: .found(earlier.cookie)])
    }

    /// Saves `new` and returns the error, checking that it holds no value.
    func save(in keychain: FakeKeychain) async -> SlackCredentialSaveError? {
        let error = await #expect(throws: SlackCredentialSaveError.self) {
            try await SlackCredentialStore(reader: keychain, writer: keychain).save(Self.new)
        }
        for value in [Self.earlier.token, Self.earlier.cookie, Self.new.token, Self.new.cookie] {
            #expect(!String(reflecting: error).contains(value))
            #expect(error?.description.contains(value) == false)
        }
        return error
    }

    @Test("a save over an earlier pair replaces both values")
    func replaces() async throws {
        let keychain = Self.withEarlierPair()

        try await SlackCredentialStore(reader: keychain, writer: keychain).save(Self.new)

        #expect(keychain.stored(Self.tokenItem) == .found(Self.new.token))
        #expect(keychain.stored(Self.cookieItem) == .found(Self.new.cookie))
        #expect(keychain.deletes.isEmpty)
    }

    /// Both values go back, not only the token: the cookie write that timed
    /// out may have taken place, as here.
    // spectra-scenario: slack-credentials / Cookie write fails for a workspace that was imported before / the earlier pair is put back
    @Test("a cookie write that times out although it took place: both earlier values are put back")
    func earlierPairIsPutBack() async throws {
        let keychain = Self.withEarlierPair()
        let failure = SlackKeychainWriteError.timedOut(service: Self.cookieItem, after: 10)
        keychain.failWrites(to: Self.cookieItem, with: failure, times: 1, storing: true)

        let error = await save(in: keychain)

        #expect(error?.outcome == .restored)
        #expect(error?.description.contains(failure.description) == true)
        #expect(error?.description.contains("The earlier session is still stored") == true)
        #expect(keychain.stored(Self.tokenItem) == .found(Self.earlier.token))
        #expect(keychain.stored(Self.cookieItem) == .found(Self.earlier.cookie))
        #expect(keychain.deletes.isEmpty)
    }

    @Test("a token write that times out although it took place is undone too, without writing the new cookie")
    func tokenWriteFails() async throws {
        let keychain = Self.withEarlierPair()
        keychain.failWrites(to: Self.tokenItem, with: .timedOut(service: Self.tokenItem, after: 10), times: 1, storing: true)

        let error = await save(in: keychain)

        #expect(error?.outcome == .restored)
        #expect(keychain.stored(Self.tokenItem) == .found(Self.earlier.token))
        #expect(keychain.stored(Self.cookieItem) == .found(Self.earlier.cookie))
        #expect(!keychain.writes.contains { $0.value == Self.new.cookie })
    }

    // spectra-scenario: slack-credentials / Cookie write fails for a new workspace / a new pair is deleted
    @Test("a cookie write that fails with no earlier pair: the new token is deleted with it")
    func newPairIsDeleted() async throws {
        let keychain = FakeKeychain([:])
        keychain.failWrites(to: Self.cookieItem, with: Self.cookieFailure)

        let error = await save(in: keychain)

        #expect(error?.outcome == .deleted)
        #expect(error?.description.contains("SLACK_TOKEN_T01 and SLACK_COOKIE_T01 were both deleted") == true)
        #expect(keychain.stored(Self.tokenItem) == .absent)
        #expect(keychain.stored(Self.cookieItem) == .absent)
    }

    @Test("half an earlier pair is no session: a failed save deletes both items", arguments: [tokenItem, cookieItem])
    func halfPairIsDeleted(only item: String) async throws {
        let keychain = FakeKeychain([item: .found("xox-fake-half")])
        keychain.failWrites(to: Self.cookieItem, with: Self.cookieFailure)

        let error = await save(in: keychain)

        #expect(error?.outcome == .deleted)
        #expect(keychain.stored(Self.tokenItem) == .absent)
        #expect(keychain.stored(Self.cookieItem) == .absent)
    }

    /// Putting the pair back fails here as well, but on an item that never
    /// changed, or with a write that took place: what decides is what the
    /// items hold, not what the writes returned.
    // spectra-scenario: slack-credentials / Writing back fails although the earlier pair is there / every write of one item fails
    @Test("when putting back fails but both items hold the earlier pair, nothing is deleted", arguments: [
        (tokenItem, tokenFailure, false),
        (cookieItem, cookieFailure, false),
        (cookieItem, .timedOut(service: cookieItem, after: 10), true),
    ])
    func intactEarlierPairIsKept(item: String, failure: SlackKeychainWriteError, storing: Bool) async throws {
        let keychain = Self.withEarlierPair()
        keychain.failWrites(to: item, with: failure, storing: storing)

        let error = await save(in: keychain)

        #expect(error?.outcome == .restored)
        #expect(error?.description.contains("The earlier session is still stored") == true)
        #expect(keychain.stored(Self.tokenItem) == .found(Self.earlier.token))
        #expect(keychain.stored(Self.cookieItem) == .found(Self.earlier.cookie))
        #expect(keychain.deletes.isEmpty)
    }

    @Test("a token that times out while it is put back does not keep the cookie from being put back")
    func bothItemsArePutBack() async throws {
        let keychain = Self.withEarlierPair()
        keychain.failWrites(to: Self.tokenItem, with: .timedOut(service: Self.tokenItem, after: 10), skipping: 1, storing: true)
        keychain.failWrites(to: Self.cookieItem, with: .timedOut(service: Self.cookieItem, after: 10), times: 1, storing: true)

        let error = await save(in: keychain)

        #expect(error?.outcome == .restored)
        #expect(keychain.stored(Self.tokenItem) == .found(Self.earlier.token))
        #expect(keychain.stored(Self.cookieItem) == .found(Self.earlier.cookie))
    }

    // spectra-scenario: slack-credentials / The earlier pair cannot be put back / the new token stays in place
    @Test("when the earlier pair cannot be put back, both items are deleted and the error says that session is lost")
    func earlierPairIsLost() async throws {
        let keychain = Self.withEarlierPair()
        keychain.failWrites(to: Self.tokenItem, with: Self.tokenFailure, skipping: 1)
        keychain.failWrites(to: Self.cookieItem, with: Self.cookieFailure, times: 1)

        let error = await save(in: keychain)

        #expect(error?.outcome == .earlierLost)
        #expect(error?.description.contains("The earlier session could not be put back") == true)
        #expect(error?.description.contains("import the workspace again") == true)
        #expect(keychain.stored(Self.tokenItem) == .absent)
        #expect(keychain.stored(Self.cookieItem) == .absent)
    }

    @Test("when putting back fails and the items can no longer be read, both are deleted")
    func unreadableAfterFailedPutBack() async throws {
        let keychain = Self.withEarlierPair()
        keychain.failWrites(to: Self.cookieItem, with: Self.cookieFailure)

        let error = await #expect(throws: SlackCredentialSaveError.self) {
            try await SlackCredentialStore(reader: ReaderThatStops(keychain, after: 2), writer: keychain).save(Self.new)
        }

        #expect(error?.outcome == .earlierLost)
        #expect(keychain.stored(Self.tokenItem) == .absent)
        #expect(keychain.stored(Self.cookieItem) == .absent)
    }

    @Test("when neither putting back nor deleting works, the error says the two items may not belong together, and both deletes were tried")
    func uncertain() async throws {
        let keychain = Self.withEarlierPair()
        keychain.failWrites(to: Self.tokenItem, with: Self.tokenFailure, skipping: 1)
        keychain.failWrites(to: Self.cookieItem, with: Self.cookieFailure, times: 1)
        keychain.failDeletes(of: Self.tokenItem, with: .failed(service: Self.tokenItem, reason: "security exited with status 1"))

        let error = await save(in: keychain)

        #expect(error?.outcome == .uncertain)
        #expect(error?.description.contains("may not belong together") == true)
        #expect(keychain.deletes == [Self.cookieItem])
    }

    // spectra-scenario: slack-credentials / The earlier pair cannot be read / an unreadable cookie stops the save
    @Test("an earlier item that cannot be read stops the save before any write", arguments: [
        (tokenItem, KeychainLookup.timedOut(after: 10)),
        (cookieItem, .unavailable(reason: "exited with status 51")),
    ])
    func unreadableEarlierItem(item: String, lookup: KeychainLookup) async throws {
        let keychain = Self.withEarlierPair()
        keychain.set(item, lookup)

        let error = await save(in: keychain)

        #expect(error?.outcome == .unchanged)
        #expect(error?.description.contains(item) == true)
        #expect(error?.description.contains("Nothing was changed") == true)
        // Both ways out: `auth remove` knows only a workspace the index lists.
        #expect(error?.description.contains("slack-all auth remove T01") == true)
        #expect(error?.description.contains("delete the item in Keychain Access") == true)
        #expect(keychain.writes.isEmpty)
        #expect(keychain.deletes.isEmpty)
        #expect(keychain.stored(item) == lookup)
    }
}

/// Reads from `keychain` until `after` reads were made; every later one times out.
private final class ReaderThatStops: KeychainItemReader {
    private let keychain: FakeKeychain
    private let limit: Int

    init(_ keychain: FakeKeychain, after limit: Int) {
        self.keychain = keychain
        self.limit = limit
    }

    func read(service: String) async -> KeychainLookup {
        keychain.reads.count < limit ? await keychain.read(service: service) : .timedOut(after: 10)
    }
}
