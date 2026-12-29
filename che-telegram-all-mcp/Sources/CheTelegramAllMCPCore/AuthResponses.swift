import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

// MARK: - auth_status response

/// Builds an MCP `CallTool.Result` for the `auth_status` tool.
///
/// Per spec requirement "`auth_status` response includes structured next-step hint"
/// (design Decision 5), the response includes:
///   - `state`: matching `TDLibClient.AuthState` raw value
///   - `next_step`: null when ready/closed, otherwise `{tool, required_args, hint}`
///     (while TDLib logs out or closes, `auth_status` again; #64)
///   - `last_error`: null when no auto-fire failure, otherwise structured payload
///   - `connection_state`, `unsynced_seconds`, `sync_stalled`: whether TDLib is
///     synced with Telegram (#63). A session Telegram has invalidated stays
///     `ready` and never syncs; once stalled, `next_step` points to `logout`.
///   - `keychain_lookup`: while TDLib waits for the phone number or the 2FA
///     password, why the last Keychain lookup for that state produced no
///     value (#95), `{credential, outcome}`; otherwise null. Never the value.
///
/// All three fields are deterministic given (state, lastError) — no env var
/// inspection. The caller is told what arguments to provide; auto-fire (if env
/// vars present) handles the same advancement concurrently via coalescing.
internal func authStatusResult(
    state: TDLibClient.AuthState,
    lastError: TDLibClient.TDError?,
    sync: TDLibSyncState.Snapshot = .init(connectionState: nil, isSynced: false, unsyncedSeconds: 0),
    keychainMiss: KeychainMiss? = nil
) -> CallTool.Result {
    // Only time spent updating makes a session stalled; offline never does.
    let stalled = state == .ready && sync.isStalled()
    let lookup = keychainLookupPayload(state: state, miss: keychainMiss)
    let nextStep = stalled
        ? stalledNextStep(updatingSeconds: sync.updatingSeconds)
        : authStatusNextStep(state: state, miss: lookup == nil ? nil : keychainMiss)
    return authStatusResult(payload: [
        "keychain_lookup": lookup ?? NSNull(),
        "state": state.rawValue,
        "next_step": nextStep ?? NSNull(),
        "last_error": authStatusLastError(lastError) ?? NSNull(),
        "connection_state": sync.connectionState ?? NSNull(),
        "unsynced_seconds": sync.unsyncedSeconds,
        "sync_stalled": stalled,
    ])
}

/// The answer with these fields; `authStatusResult(syncProcess:now:)` uses it too.
internal func authStatusResult(payload: [String: Any]) -> CallTool.Result {
    let data = (try? JSONOutput.data(payload))
        ?? Data(#"{"state":"unknown","next_step":null,"last_error":null,"connection_state":null,"unsynced_seconds":0,"sync_stalled":false,"keychain_lookup":null}"#.utf8)
    let json = String(data: data, encoding: .utf8) ?? ""
    return CallTool.Result(
        content: [.text(json)],
        isError: false
    )
}

/// `next_step` when TDLib is authorized but has been updating without
/// finishing for the stall threshold (#63). `logout` resets the local session
/// and a new login needs a code, so the hint asks for the user first.
internal func stalledNextStep(updatingSeconds: Int) -> [String: Any] {
    [
        "tool": "logout",
        "required_args": [String](),
        "hint": "TDLib has been updating for \(updatingSeconds) s without finishing although it is logged in. "
            + "A session invalidated by Telegram (for example, the same session used in two places at once) is the likely cause. "
            + "First ask the user: logout resets the local session (its data is moved aside, not deleted) and logging in "
            + "again needs a code sent to the account. With their agreement, call logout, then log in again with auth_run.",
    ]
}

/// `keychain_lookup`: which credential TDLib waits for and why its last
/// Keychain lookup produced no value; nil outside those two states (#95).
private func keychainLookupPayload(state: TDLibClient.AuthState, miss: KeychainMiss?) -> [String: String]? {
    guard let miss else { return nil }
    switch state {
    case .waitingForPhoneNumber: return ["credential": "phone", "outcome": miss.rawValue]
    case .waitingForPassword: return ["credential": "password", "outcome": miss.rawValue]
    case .waitingForParameters, .waitingForCode, .ready, .closing, .closed: return nil
    }
}

/// The opening sentence of a hint after a Keychain lookup produced no value.
private func keychainMissSentence(_ miss: KeychainMiss, credential: String) -> String {
    switch miss {
    case .notStored: return "No \(credential) is stored in the Keychain. "
    case .timedOut: return "The Keychain did not answer within \(Int(SecurityCLICredentialSource().timeout)) seconds; it is probably locked. "
    case .unavailable: return "Reading the Keychain failed (the server log has the details). "
    }
}

internal func authStatusNextStep(state: TDLibClient.AuthState, miss: KeychainMiss? = nil) -> [String: Any]? {
    let account = SecurityCLICredentialSource.account, item = KeychainCredential.password.rawValue
    switch state {
    case .ready, .closed:
        return nil
    case .waitingForParameters:
        return [
            "tool": "auth_run",
            "required_args": ["api_id", "api_hash"],
            "hint": "Provide Telegram API credentials. Get them from https://my.telegram.org/apps.",
        ]
    case .waitingForPhoneNumber:
        return [
            "tool": "auth_run",
            "required_args": ["phone"],
            "hint": (miss.map { keychainMissSentence($0, credential: "phone number") } ?? "")
                + "Provide your Telegram phone number in international format (e.g., +886912345678).",
        ]
    case .waitingForCode:
        return [
            "tool": "auth_run",
            "required_args": ["code"],
            "hint": "Enter the verification code Telegram sent to your registered device.",
        ]
    case .closing:
        // Spec: "every other state" gets an object. Nothing can be sent while
        // TDLib logs out or closes; it reaches `closed` on its own (#64).
        return [
            "tool": "auth_status",
            "required_args": [String](),
            "hint": "TDLib is logging out or closing; call auth_status again in a few seconds.",
        ]
    case .waitingForPassword:
        return [
            "tool": "auth_run",
            "required_args": ["password"],
            // The Keychain comes first: an argument passes through the
            // conversation, which is what #49 keeps the password out of (#95).
            "hint": (miss.map { keychainMissSentence($0, credential: "2FA password") } ?? "")
                + "The 2FA password is read from the Keychain item \(item) (account \(account)) when it is stored there "
                + "and the server's environment has no \(item). Ask the user to store it in their own terminal "
                + "(security add-generic-password -a \(account) -s \(item) -U -w, which prompts for it) "
                + "or to unlock the Keychain, then call auth_run with no arguments. "
                + "Pass password only if the user chooses to type it here: it then passes through this conversation.",
        ]
    }
}

private func authStatusLastError(_ error: TDLibClient.TDError?) -> [String: Any]? {
    guard let error else { return nil }
    switch error {
    case .tdlibError(let code, let message), .unknownChat(_, let code, let message):
        return [
            "type": "tdlib_error",
            "code": code,
            "message": message,
        ]
    case .notAuthenticated, .missingCredentials, .sessionClosed:
        // Spec scope is "Auto-fire failure surfacing" — only TDLib-origin errors
        // populate lastAutoFireError. Other TDError cases shouldn't reach this
        // serializer, but if they do, return a coherent shape.
        return [
            "type": "client_error",
            "message": error.errorDescription ?? "client error",
        ]
    }
}

// MARK: - auth_run state-machine routing

/// Decision returned by `decideAuthRunAction`, used by Server's `auth_run`
/// handler to dispatch to the correct TDLibClient method.
internal enum AuthRunAction: Equatable, CustomStringConvertible {
    case callSetParameters(apiId: Int, apiHash: String)
    case callSendPhone(String)
    case callSendCode(String)
    case callSendPassword(String)
    case noOpReady
    /// TDLib is logging out or closing: nothing is sent, the state is reported (#64).
    case reportClosing
    case errorClosed
    case needsArgs([String])

    /// Never shows a credential (#96); the API ID and argument names are not secret.
    var description: String {
        switch self {
        case .callSetParameters(let apiId, _): return "callSetParameters(apiId: \(apiId), apiHash: <redacted>)"
        case .callSendPhone: return "callSendPhone(<redacted>)"
        case .callSendCode: return "callSendCode(<redacted>)"
        case .callSendPassword: return "callSendPassword(<redacted>)"
        case .noOpReady: return "noOpReady"
        case .reportClosing: return "reportClosing"
        case .errorClosed: return "errorClosed"
        case .needsArgs(let args): return "needsArgs(\(args))"
        }
    }
}

/// Pure routing function for the `auth_run` MCP tool.
///
/// - Caller-supplied args take precedence over env vars (caller knows
///   what they want; env vars are convenience defaults), and env vars over
///   the Keychain values the server looked up (PsychQuant/che-msg#49).
/// - For `waitingForCode`, env vars MUST NOT be honored — the SMS code
///   is one-shot delivery. Caller arg is required.
internal func decideAuthRunAction(
    state: TDLibClient.AuthState,
    phone: String?,
    code: String?,
    password: String?,
    envApiId: Int?,
    envApiHash: String?,
    envPhone: String?,
    envPassword: String?,
    keychainPhone: String? = nil,
    keychainPassword: String? = nil
) -> AuthRunAction {
    switch state {
    case .waitingForParameters:
        if let id = envApiId, let hash = envApiHash {
            return .callSetParameters(apiId: id, apiHash: hash)
        }
        return .needsArgs(["api_id", "api_hash"])

    case .waitingForPhoneNumber:
        if let arg = phone { return .callSendPhone(arg) }
        if let env = envPhone { return .callSendPhone(env) }
        if let stored = keychainPhone { return .callSendPhone(stored) }
        return .needsArgs(["phone"])

    case .waitingForCode:
        if let arg = code { return .callSendCode(arg) }
        return .needsArgs(["code"])

    case .waitingForPassword:
        if let arg = password { return .callSendPassword(arg) }
        if let env = envPassword { return .callSendPassword(env) }
        if let stored = keychainPassword { return .callSendPassword(stored) }
        return .needsArgs(["password"])

    case .ready:
        return .noOpReady

    case .closing:
        return .reportClosing

    case .closed:
        return .errorClosed
    }
}

/// Which credential `auth_run` must read from the Keychain before deciding,
/// if any (PsychQuant/che-msg#49): only for the phone number or the 2FA
/// password, and only when neither the caller's argument nor the environment
/// provides it. Never for the SMS code.
internal func authRunKeychainLookup(state: TDLibClient.AuthState, phone: String?, password: String?,
                                    envPhone: String?, envPassword: String?) -> KeychainCredential? {
    switch state {
    case .waitingForPhoneNumber where phone == nil && envPhone == nil:
        return .phone
    case .waitingForPassword where password == nil && envPassword == nil:
        return .password
    default:
        return nil
    }
}

/// The Keychain values `auth_run` may route with, after its lookup returned
/// (verify round 1 of #49): the lookup ran with no lock held, so the state can
/// have moved on (for example the background auto-fire sent the value). A
/// value is used only while the state still asks for the credential it was
/// read for; otherwise both are nil and `auth_run` routes on the new state.
internal func authRunKeychainValues(lookedUp: KeychainCredential?, value: String?, stateNow: TDLibClient.AuthState,
                                    phone: String?, password: String?,
                                    envPhone: String?, envPassword: String?) -> (phone: String?, password: String?) {
    guard let lookedUp, let value,
          authRunKeychainLookup(state: stateNow, phone: phone, password: password,
                                envPhone: envPhone, envPassword: envPassword) == lookedUp else { return (nil, nil) }
    return lookedUp == .phone ? (value, nil) : (nil, value)
}

/// The action `auth_run` takes once its Keychain lookup (if any) has returned,
/// routed on `stateNow`, the state read after the lookup (#49). A value found
/// for a state that has moved on is dropped by `authRunKeychainValues`.
internal func decideAuthRunActionAfterLookup(lookedUp: KeychainCredential?, value: String?,
                                             stateNow: TDLibClient.AuthState,
                                             phone: String?, code: String?, password: String?,
                                             envApiId: Int?, envApiHash: String?,
                                             envPhone: String?, envPassword: String?) -> AuthRunAction {
    let keychain = authRunKeychainValues(lookedUp: lookedUp, value: value, stateNow: stateNow,
                                         phone: phone, password: password,
                                         envPhone: envPhone, envPassword: envPassword)
    return decideAuthRunAction(state: stateNow, phone: phone, code: code, password: password,
                               envApiId: envApiId, envApiHash: envApiHash,
                               envPhone: envPhone, envPassword: envPassword,
                               keychainPhone: keychain.phone, keychainPassword: keychain.password)
}

