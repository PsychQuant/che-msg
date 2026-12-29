import XCTest
@testable import TelegramAllLib

/// The client of the sync process does nothing on its own (PsychQuant/che-msg#62).
final class AutoFireSwitchTests: XCTestCase {
    private let environment = ["TELEGRAM_API_ID": "11", "TELEGRAM_API_HASH": "env-hash",
                               "TELEGRAM_PHONE": "+886900000417", "TELEGRAM_2FA_PASSWORD": "stored-secret"]

    // spectra-scenario: telegram-sync-process / No credentials are sent / values that are there and are not used
    func testWithoutTheAutoFireNoValueIsSentOrLookedUp() {
        let server = AutoFireSteps(enabled: true, environment: environment)
        let sync = AutoFireSteps(enabled: false, environment: environment)
        XCTAssertEqual(server.credential(in: .waitingForPhoneNumber), .fire("+886900000417"))
        XCTAssertEqual(server.credential(in: .waitingForPassword), .fire("stored-secret"))
        XCTAssertEqual(server.parameters(in: .waitingForParameters), .fireSetParameters(apiId: 11, apiHash: "env-hash"))
        let states: [TDLibClient.AuthState] = [.waitingForParameters, .waitingForPhoneNumber, .waitingForCode,
                                               .waitingForPassword, .ready, .closing, .closed]
        for state in states {
            XCTAssertEqual(sync.credential(in: state), .nothing, "\(state)")
            XCTAssertEqual(sync.parameters(in: state), .noOp, "\(state)")
            // Nor from the Keychain, when the environment has none.
            XCTAssertEqual(AutoFireSteps(enabled: false, environment: [:]).credential(in: state), .nothing, "\(state)")
        }
        XCTAssertEqual(AutoFireSteps(enabled: true, environment: [:]).credential(in: .waitingForPassword), .lookUp(.password))
    }
}
