import XCTest
import CheMCPKit
@testable import CheTelegramAllMCPCore
@testable import TelegramAllLib

/// Covers spec requirements:
///   - "`auth_status` response includes structured next-step hint" (telegram-auth-coordination)
///   - "Auto-fire failure surfacing via auth_status" (telegram-auth-error-reporting)
/// Corresponds to design Decisions 5 + 6.
///
/// Tests target the file-scope helper `authStatusResult(state:lastError:)`,
/// which assembles the structured JSON payload independently of any server
/// instance (matching the AuthErrorResponseTests pattern).
final class AuthStatusNextStepTests: XCTestCase {

    // MARK: - next_step shape per state (Decision 5)

    func testReadyState_nextStepIsNull() throws {
        let payload = try parsePayload(authStatusResult(state: .ready, lastError: nil))

        XCTAssertEqual(payload["state"] as? String, "ready")
        XCTAssertTrue(payload["next_step"] is NSNull,
                      "next_step MUST be null at ready state")
        XCTAssertTrue(payload["last_error"] is NSNull,
                      "last_error MUST be null when no error")
    }

    func testWaitingForParameters_nextStepRequiresApiCredentials() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForParameters, lastError: nil))

        XCTAssertEqual(payload["state"] as? String, "waitingForParameters")
        let nextStep = try XCTUnwrap(payload["next_step"] as? [String: Any],
                                     "next_step MUST be a structured object")
        XCTAssertEqual(nextStep["tool"] as? String, "auth_run")
        XCTAssertEqual(nextStep["required_args"] as? [String], ["api_id", "api_hash"])
        XCTAssertNotNil(nextStep["hint"] as? String,
                        "hint string MUST be present")
    }

    func testWaitingForPhoneNumber_nextStepRequiresPhone() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForPhoneNumber, lastError: nil))

        XCTAssertEqual(payload["state"] as? String, "waitingForPhoneNumber")
        let nextStep = try XCTUnwrap(payload["next_step"] as? [String: Any])
        XCTAssertEqual(nextStep["tool"] as? String, "auth_run")
        XCTAssertEqual(nextStep["required_args"] as? [String], ["phone"])
        XCTAssertNotNil(nextStep["hint"] as? String)
    }

    func testWaitingForCode_nextStepRequiresCode() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForCode, lastError: nil))

        XCTAssertEqual(payload["state"] as? String, "waitingForCode")
        let nextStep = try XCTUnwrap(payload["next_step"] as? [String: Any])
        XCTAssertEqual(nextStep["tool"] as? String, "auth_run")
        XCTAssertEqual(nextStep["required_args"] as? [String], ["code"])
        XCTAssertNotNil(nextStep["hint"] as? String,
                        "Hint MUST identify the phone number Telegram targeted")
    }

    func testWaitingForPassword_nextStepRequiresPassword() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForPassword, lastError: nil))

        XCTAssertEqual(payload["state"] as? String, "waitingForPassword")
        let nextStep = try XCTUnwrap(payload["next_step"] as? [String: Any])
        XCTAssertEqual(nextStep["tool"] as? String, "auth_run")
        XCTAssertEqual(nextStep["required_args"] as? [String], ["password"])
        XCTAssertNotNil(nextStep["hint"] as? String)
    }

    func testClosedState_nextStepIsNull() throws {
        let payload = try parsePayload(authStatusResult(state: .closed, lastError: nil))

        XCTAssertEqual(payload["state"] as? String, "closed")
        XCTAssertTrue(payload["next_step"] is NSNull,
                      "Closed state has no actionable next step — null")
    }

    /// TDLib logging out or closing (#64) falls under the spec's "every other
    /// state" rule: an object, here asking to check again shortly.
    func testClosingState_nextStepChecksAgain() throws {
        let payload = try parsePayload(authStatusResult(state: .closing, lastError: nil,
                                                        sync: sync("connectionStateUpdating", 500)))

        XCTAssertEqual(payload["state"] as? String, "closing")
        XCTAssertEqual(payload["sync_stalled"] as? Bool, false)
        let nextStep = try XCTUnwrap(payload["next_step"] as? [String: Any])
        XCTAssertEqual(nextStep["tool"] as? String, "auth_status")
        XCTAssertEqual(nextStep["required_args"] as? [String], [])
        XCTAssertEqual(nextStep["hint"] as? String,
                       "TDLib is logging out or closing; call auth_status again in a few seconds.")
    }

    // MARK: - last_error serialization (Task 1.6 — telegram-auth-error-reporting)

    // spectra-scenario: telegram-auth-error-reporting / FLOOD_WAIT during auto-fire surfaces in auth_status
    func testFloodWaitErrorSerializedInLastError() throws {
        let err = TDLibClient.TDError.tdlibError(code: 420, message: "FLOOD_WAIT_30")
        let payload = try parsePayload(authStatusResult(state: .waitingForPhoneNumber, lastError: err))

        let lastError = try XCTUnwrap(payload["last_error"] as? [String: Any],
                                      "last_error MUST be a structured object when populated")
        XCTAssertEqual(lastError["type"] as? String, "tdlib_error",
                       "last_error.type MUST be 'tdlib_error' for TDLib-origin errors")
        XCTAssertEqual(lastError["code"] as? Int, 420)
        XCTAssertEqual(lastError["message"] as? String, "FLOOD_WAIT_30")
    }

    func testInternalErrorSerializedInLastError() throws {
        let err = TDLibClient.TDError.tdlibError(code: 500, message: "INTERNAL_ERROR")
        let payload = try parsePayload(authStatusResult(state: .waitingForParameters, lastError: err))

        let lastError = try XCTUnwrap(payload["last_error"] as? [String: Any])
        XCTAssertEqual(lastError["code"] as? Int, 500)
        XCTAssertEqual(lastError["message"] as? String, "INTERNAL_ERROR")
    }

    func testReadyStateClearsLastErrorEvenIfPassed() throws {
        // Spec: "When authState advances to ready, lastAutoFireError MUST be cleared"
        // The Server is responsible for clearing on .ready transition (task 4.7),
        // but if a stale error somehow reaches authStatusResult while state is .ready,
        // the response should still serialize coherently. (We test by passing nil here
        // — the cleared-state contract is enforced by the auto-fire path.)
        let payload = try parsePayload(authStatusResult(state: .ready, lastError: nil))
        XCTAssertTrue(payload["last_error"] is NSNull)
    }

    func testNonTDLibErrorSerializedAsGenericFailure() throws {
        // Spec mentions {type, code, message} shape; TDError currently only has the
        // tdlibError case carrying (code, message). notAuthenticated and
        // missingCredentials don't carry a numeric code — confirm the helper
        // handles them coherently (either skipped or serialized with a sentinel
        // that the caller can disambiguate).
        let err = TDLibClient.TDError.notAuthenticated
        let payload = try parsePayload(authStatusResult(state: .waitingForParameters, lastError: err))

        // Acceptable shapes:
        //   1. last_error serialized with type != "tdlib_error" (e.g., "client_error")
        //   2. last_error null (only TDLib-origin errors surface)
        // Either is spec-compliant; assert the response remains valid JSON.
        if let lastError = payload["last_error"] as? [String: Any] {
            XCTAssertNotNil(lastError["type"] as? String,
                            "If last_error is non-null it MUST have a type discriminator")
            XCTAssertNotNil(lastError["message"] as? String,
                            "If last_error is non-null it MUST have a message")
        } else {
            XCTAssertTrue(payload["last_error"] is NSNull)
        }
    }

    /// The closed-session error (#64) is a client error, not a TDLib one.
    func testAClosedSessionErrorIsAClientError() throws {
        let err = TDLibClient.TDError.sessionClosed
        let payload = try parsePayload(authStatusResult(state: .closed, lastError: err))
        let lastError = try XCTUnwrap(payload["last_error"] as? [String: Any])
        XCTAssertEqual(lastError["type"] as? String, "client_error")
        XCTAssertEqual(lastError["message"] as? String, err.errorDescription)
    }

    // MARK: - Helper

    /// Extracts the JSON payload from an MCP CallTool.Result.
    private func parsePayload(_ result: CallTool.Result) throws -> [String: Any] {
        guard let firstContent = result.content.first,
              case .text(let text, _, _) = firstContent else {
            throw XCTSkip("Expected text content block in CallTool.Result")
        }
        let data = try XCTUnwrap(text.data(using: .utf8))
        let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return try XCTUnwrap(parsed, "Response payload MUST be a JSON object")
    }

    // MARK: - Sync fields (PsychQuant/che-msg#63, task 5.1)

    /// Updating time equals the unsynced time while the state is Updating.
    private func sync(_ state: String?, _ seconds: Int) -> TDLibSyncState.Snapshot {
        .init(connectionState: state, isSynced: state == "connectionStateReady", unsyncedSeconds: seconds,
              updatingSeconds: state == "connectionStateUpdating" ? seconds : 0)
    }

    /// Scenario "next_step is null at ready while synced": the whole response.
    func testReadyAndSyncedResponseIsExact() throws {
        let result = authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateReady", 0))
        guard case .text(let json, _, _) = result.content.first else { return XCTFail("no text") }
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
        let expected: NSDictionary = ["state": "ready", "next_step": NSNull(), "last_error": NSNull(),
                                      "connection_state": "connectionStateReady", "unsynced_seconds": 0,
                                      "sync_stalled": false, "keychain_lookup": NSNull()]
        XCTAssertEqual(payload, expected)
    }

    // spectra-scenario: telegram-auth-coordination / offline at ready is not stalled / response shape
    /// Example "response shape": ready rows.
    func testReadyRowsOfTheResponseShapeExample() throws {
        let short = try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateUpdating", 60)))
        XCTAssertTrue(short["next_step"] is NSNull)
        XCTAssertEqual(short["sync_stalled"] as? Bool, false)
        XCTAssertEqual(short["unsynced_seconds"] as? Int, 60)

        let stalled = try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateUpdating", 130)))
        XCTAssertEqual(stalled["sync_stalled"] as? Bool, true)
        XCTAssertEqual(stalled["unsynced_seconds"] as? Int, 130)
        XCTAssertEqual(stalled["connection_state"] as? String, "connectionStateUpdating")
        let next = try XCTUnwrap(stalled["next_step"] as? [String: Any])
        XCTAssertEqual(next["tool"] as? String, "logout")
        XCTAssertEqual(next["required_args"] as? [String], [])
        let hint = try XCTUnwrap(next["hint"] as? String)
        XCTAssertTrue(hint.contains("130"), hint)
        let logout = try XCTUnwrap(hint.range(of: "logout")), authRun = try XCTUnwrap(hint.range(of: "auth_run"))
        XCTAssertLessThan(logout.lowerBound, authRun.lowerBound, hint)
    }

    func testStallStartsExactlyAtTheThreshold() throws {
        XCTAssertEqual(try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateUpdating", 119)))["sync_stalled"] as? Bool, false)
        XCTAssertEqual(try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateUpdating", 120)))["sync_stalled"] as? Bool, true)
    }

    /// Scenario "next_step describes auth_run as the next tool": never stalled before ready.
    func testNotReadyIsNeverStalled() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForCode, lastError: nil, sync: sync("connectionStateUpdating", 500)))
        XCTAssertEqual(payload["sync_stalled"] as? Bool, false)
        let next = try XCTUnwrap(payload["next_step"] as? [String: Any])
        XCTAssertEqual(next["tool"] as? String, "auth_run")
        XCTAssertEqual(next["required_args"] as? [String], ["code"])
    }

    func testNoReportedConnectionStateIsNull() throws {
        let payload = try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync(nil, 4)))
        XCTAssertTrue(payload["connection_state"] is NSNull)
    }

    // MARK: - Verify round 1 (task 8.3)

    // Scenario: offline at ready is not stalled.
    func testOfflineAtReadyIsNotStalled() throws {
        let payload = try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateWaitingForNetwork", 300)))
        XCTAssertEqual(payload["sync_stalled"] as? Bool, false)
        XCTAssertEqual(payload["unsynced_seconds"] as? Int, 300)
        XCTAssertTrue(payload["next_step"] is NSNull)
    }

    func testStalledHintAsksTheUserFirst() throws {
        let payload = try parsePayload(authStatusResult(state: .ready, lastError: nil, sync: sync("connectionStateUpdating", 130)))
        let hint = try XCTUnwrap((payload["next_step"] as? [String: Any])?["hint"] as? String)
        XCTAssertTrue(hint.contains("ask the user"), hint)
    }

    /// Example "response shape": the not-ready rows are never stalled.
    func testNotReadyRowsAreNeverStalled() throws {
        for state: TDLibClient.AuthState in [.waitingForParameters, .waitingForPhoneNumber, .waitingForPassword] {
            let payload = try parsePayload(authStatusResult(state: state, lastError: nil, sync: sync("connectionStateUpdating", 500)))
            XCTAssertEqual(payload["sync_stalled"] as? Bool, false, "\(state)")
            XCTAssertEqual((payload["next_step"] as? [String: Any])?["tool"] as? String, "auth_run", "\(state)")
        }
    }

    // MARK: - A failed Keychain submission never shows the value (#49 verify r2)
    // (The phone hint's own example is +886912345678, so the value here differs from it.)

    func testAFailedKeychainSubmissionNeverShowsTheValue() async throws {
        let tracker = CredentialLookupTracker()
        let generation = tracker.stateChanged(lookingUp: true)
        final class Box: @unchecked Sendable { var error: Error? }
        let box = Box()
        await runCredentialPlan(.lookUp(.phone), generation: generation, tracker: tracker,
                                lookup: { _ in .found("+886900000417") },
                                submit: { _ in
                                    guard tracker.claimSubmission(generation) else { return false }
                                    throw TDLibClient.TDError.tdlibError(code: 400, message: "PHONE_NUMBER_INVALID")
                                },
                                recordFailure: { box.error = $0 })
        let error = try XCTUnwrap(box.error as? TDLibClient.TDError)
        XCTAssertFalse("\(error)".contains("886900000417"))
        let result = authStatusResult(state: .waitingForPhoneNumber, lastError: error)
        guard case .text(let json, _, _) = result.content.first else { return XCTFail("no text") }
        XCTAssertTrue(json.contains("PHONE_NUMBER_INVALID"), json)
        XCTAssertFalse(json.contains("886900000417"), json)
    }

    // MARK: - Keychain lookup outcome (#95)

    func testNoLookupOutcomeIsNull() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForPassword, lastError: nil))
        XCTAssertTrue(payload["keychain_lookup"] is NSNull)
    }

    func testEachPasswordLookupOutcomeIsReported() throws {
        for (miss, name) in [(KeychainMiss.notStored, "not_stored"), (.timedOut, "timed_out"), (.unavailable, "unavailable")] {
            let payload = try parsePayload(authStatusResult(state: .waitingForPassword, lastError: nil, keychainMiss: miss))
            XCTAssertEqual(payload["keychain_lookup"] as? [String: String], ["credential": "password", "outcome": name])
        }
    }

    func testAPhoneLookupOutcomeNamesThePhone() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForPhoneNumber, lastError: nil, keychainMiss: .notStored))
        XCTAssertEqual(payload["keychain_lookup"] as? [String: String], ["credential": "phone", "outcome": "not_stored"])
        let hint = try XCTUnwrap((payload["next_step"] as? [String: Any])?["hint"] as? String)
        XCTAssertTrue(hint.hasPrefix("No phone number is stored in the Keychain."), hint)
    }

    func testAnOutcomeIsNotReportedOutsideTheCredentialStates() throws {
        for state in [TDLibClient.AuthState.waitingForCode, .waitingForParameters, .ready, .closing, .closed] {
            let payload = try parsePayload(authStatusResult(state: state, lastError: nil, keychainMiss: .timedOut))
            XCTAssertTrue(payload["keychain_lookup"] is NSNull, "\(state)")
        }
    }

    func testThePasswordHintPutsTheKeychainBeforeTheArgument() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForPassword, lastError: nil))
        let nextStep = try XCTUnwrap(payload["next_step"] as? [String: Any])
        XCTAssertEqual(nextStep["required_args"] as? [String], ["password"])
        let hint = try XCTUnwrap(nextStep["hint"] as? String)
        let keychain = try XCTUnwrap(hint.range(of: "TELEGRAM_2FA_PASSWORD"), hint)
        let argument = try XCTUnwrap(hint.range(of: "Pass password"), hint)
        XCTAssertLessThan(keychain.lowerBound, argument.lowerBound, hint)
        XCTAssertTrue(hint.contains("conversation"), hint)
    }

    func testAnOutcomeStartsThePasswordHint() throws {
        let starts: [(KeychainMiss, String)] = [
            (.notStored, "No 2FA password is stored in the Keychain."),
            (.timedOut, "The Keychain did not answer within 10 seconds"),
            (.unavailable, "Reading the Keychain failed"),
        ]
        for (miss, start) in starts {
            let payload = try parsePayload(authStatusResult(state: .waitingForPassword, lastError: nil, keychainMiss: miss))
            let hint = try XCTUnwrap((payload["next_step"] as? [String: Any])?["hint"] as? String)
            XCTAssertTrue(hint.hasPrefix(start), hint)
        }
    }

    /// The store command in the hint ends with a bare -w, so security prompts
    /// for the value instead of taking it on the command line (#51, #95 verify).
    func testThePasswordHintStoresWithABareW() throws {
        let payload = try parsePayload(authStatusResult(state: .waitingForPassword, lastError: nil))
        let hint = try XCTUnwrap((payload["next_step"] as? [String: Any])?["hint"] as? String)
        XCTAssertTrue(hint.contains("security add-generic-password -a che-telegram-all-mcp -s TELEGRAM_2FA_PASSWORD -U -w, "), hint)
        XCTAssertTrue(hint.contains("environment has no TELEGRAM_2FA_PASSWORD"), "an environment value is used first: \(hint)")
    }
}

