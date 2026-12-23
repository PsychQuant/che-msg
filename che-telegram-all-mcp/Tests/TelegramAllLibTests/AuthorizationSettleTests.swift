import XCTest
@testable import TelegramAllLib

/// A client opened on demand must not answer its first call while TDLib is
/// still logging in (PsychQuant/che-msg#58): the server waits until
/// authorization has gone as far as it can without a caller.
final class AuthorizationSettleTests: XCTestCase {
    private func settled(_ state: TDLibClient.AuthState, error: Bool = false, apiId: Int? = nil, apiHash: String? = nil,
                         phone: String? = nil, password: String? = nil,
                         keychain: CredentialLookupStatus = .notNeeded) -> Bool {
        authorizationIsSettled(state: state, hasAutoFireError: error, envApiId: apiId, envApiHash: apiHash,
                               envPhone: phone, envPassword: password, keychainLookup: keychain)
    }

    func testReadyAndClosedAreSettled() {
        XCTAssertTrue(settled(.ready, apiId: 1, apiHash: "h"))
        XCTAssertTrue(settled(.closed, apiId: 1, apiHash: "h"))
    }

    func testParametersStillToBeSentAutomaticallyAreNotSettled() {
        XCTAssertFalse(settled(.waitingForParameters, apiId: 1, apiHash: "h"))
        XCTAssertTrue(settled(.waitingForParameters))
    }

    func testPhoneAndPasswordWaitOnlyWhileTheEnvironmentCanSupplyThem() {
        XCTAssertFalse(settled(.waitingForPhoneNumber, phone: "+886900000000"))
        XCTAssertTrue(settled(.waitingForPhoneNumber))
        XCTAssertFalse(settled(.waitingForPassword, password: "pw"))
        XCTAssertTrue(settled(.waitingForPassword))
    }

    func testCodeNeedsACallerSoItIsSettled() {
        XCTAssertTrue(settled(.waitingForCode, apiId: 1, apiHash: "h", phone: "+886900000000", password: "pw"))
    }

    func testAFailedAutomaticStepIsSettled() {
        XCTAssertTrue(settled(.waitingForParameters, error: true, apiId: 1, apiHash: "h"))
    }

    /// Logging out or closing ends in `closed` without a caller, so it is not
    /// as far as authorization can go (#64); as in every state, a failed
    /// automatic step still settles it.
    func testClosingIsNotSettledUntilItHasClosed() {
        XCTAssertFalse(settled(.closing))
        XCTAssertFalse(settled(.closing, apiId: 1, apiHash: "h", phone: "+886900000000", password: "pw"))
        XCTAssertTrue(settled(.closing, error: true))
    }

    // MARK: - Keychain lookup (PsychQuant/che-msg#49; spec example "settled by lookup status")

    // spectra-scenario: telegram-auth-coordination / authorization is not settled while the Keychain lookup runs / settled by lookup status
    // spectra-scenario: telegram-tdlib-lifecycle / First call waits for the 2FA password from the Keychain
    func testALookupInProgressIsNotSettled() {
        XCTAssertFalse(settled(.waitingForPassword, keychain: .pending))
        XCTAssertFalse(settled(.waitingForPhoneNumber, keychain: .pending))
    }

    // spectra-scenario: telegram-auth-coordination / authorization is not settled while the Keychain lookup runs / settled by lookup status
    func testAFoundValueBeingSubmittedIsNotSettled() {
        XCTAssertFalse(settled(.waitingForPassword, keychain: .found))
    }

    // spectra-scenario: telegram-auth-coordination / authorization is not settled while the Keychain lookup runs / settled by lookup status
    func testNoValueInTheKeychainIsSettled() {
        XCTAssertTrue(settled(.waitingForPassword, keychain: .absent))
        XCTAssertTrue(settled(.waitingForPhoneNumber, keychain: .absent))
    }

    // spectra-scenario: telegram-auth-coordination / authorization is not settled while the Keychain lookup runs / settled by lookup status
    func testAFailedSubmissionOfAKeychainValueIsSettled() {
        XCTAssertTrue(settled(.waitingForPassword, error: true, keychain: .found))
    }

    func testAnEnvironmentValueStillWaitsWithoutALookup() {
        XCTAssertFalse(settled(.waitingForPhoneNumber, phone: "+886900000000", keychain: .notNeeded))
    }

    // spectra-scenario: telegram-auth-coordination / authorization is not settled while the Keychain lookup runs / settled by lookup status
    func testCodeIsSettledWhateverTheLookupSays() {
        XCTAssertTrue(settled(.waitingForCode, keychain: .notNeeded))
    }
}
