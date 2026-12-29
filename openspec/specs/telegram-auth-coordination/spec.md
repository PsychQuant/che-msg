# telegram-auth-coordination Specification

## Purpose

Defines the contract for coordinating concurrent authentication-method invocations and the auto-fire flow in `che-telegram-all-mcp`. Establishes lock-protected state, coalesced execution of the four authentication methods, an auto-fire chain that covers TDLib parameters / phone / password steps from environment, the explicit one-shot `auth_run` MCP tool that drives the state machine, and the structured `next_step` hint surfaced via `auth_status`. Out of scope: error reporting payload shape (covered by `telegram-auth-error-reporting`) and chat/message operations.

## Requirements

### Requirement: Coalesced execution of authentication methods

The Telegram authentication client SHALL coalesce concurrent invocations of the four authentication methods — `setParameters`, `sendPhoneNumber`, `sendAuthCode`, `sendPassword` — such that two callers invoking the same method while a prior call is in flight observe the same outcome (success or failure) without issuing a second TDLib request. The client MUST use a non-reentrant lock (e.g., `OSAllocatedUnfairLock`) to protect the in-flight task handle for each of the four methods, and MUST NOT hold the lock across a Swift Concurrency suspend point.

#### Scenario: two concurrent setParameters callers share one TDLib request

- **WHEN** caller A invokes `setParameters(apiId: 1, apiHash: "h")` and, while A's TDLib request is still in flight, caller B invokes `setParameters(apiId: 1, apiHash: "h")`
- **THEN** only one `setTdlibParameters` call is sent to TDLib, and both callers either complete successfully or both throw the same error mapped from the underlying TDLib response

##### Example: timeline

| Time | Event |
| ---- | ----- |
| t0 | Caller A acquires lock, sees no in-flight task, creates task T, releases lock |
| t1 | A awaits T's result |
| t2 | Caller B acquires lock, sees in-flight task T, releases lock |
| t3 | B awaits T's result (same task) |
| t4 | T completes (success or `TDError.tdlibError(...)`) |
| t5 | Both A and B observe T's outcome |

#### Scenario: auto-fire path coalesces with manual path

- **WHEN** the TDLib update broadcast triggers `autoSetParametersIfAvailable` AND a manual `auth_set_parameters` MCP call arrives before the auto-fire task completes
- **THEN** both code paths route through the same coalesced task — only one `setTdlibParameters` request reaches TDLib


<!-- @trace
source: improve-auth-coordination-and-auto-flow
updated: 2026-04-26
code:
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Tests/E2ETests/TelegramE2ETests.swift
  - .agents/skills/spectra-ask/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AutoFireChainTests.swift
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthCoalescingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthStatusNextStepTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthRunHandlerTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/AuthResponses.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/AuthCoalescing.swift
  - che-telegram-all-mcp/README.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthStateLockingTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
-->

---
### Requirement: Authentication state and credential cache are lock-protected

The Telegram authentication client SHALL protect read and write access to its mutable authentication state — `authState`, `cachedApiId`, `cachedApiHash`, `lastAutoFireError`, and the four in-flight task handles — using the same lock that coalesces method invocations. Reads MUST NOT observe partially-written state. The client SHALL NOT expose direct property access to these fields outside the lock; callers retrieve `authState` via a method that acquires the lock for the duration of the read.

#### Scenario: callback thread and stdio thread access authState

- **WHEN** the TDLib callback thread updates `authState` via `handleAuthStateUpdate` AND the stdio MCP handler thread reads `authState` to serialize an `auth_status` response in the same window
- **THEN** the read returns either the pre-update or post-update value atomically — never a torn value or a Swift data-race trap


<!-- @trace
source: improve-auth-coordination-and-auto-flow
updated: 2026-04-26
code:
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Tests/E2ETests/TelegramE2ETests.swift
  - .agents/skills/spectra-ask/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AutoFireChainTests.swift
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthCoalescingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthStatusNextStepTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthRunHandlerTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/AuthResponses.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/AuthCoalescing.swift
  - che-telegram-all-mcp/README.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthStateLockingTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
-->

---
### Requirement: Auto-fire chain covers params, phone, and password steps

When the TDLib authorization state advances to `WaitTdlibParameters`, `WaitPhoneNumber`, or `WaitPassword`, the client SHALL attempt automatic submission if the corresponding credential is available from one of its sources, taken in the order the table lists:

| TDLib state | Auto-fire credential sources (first one with a value wins) |
| --- | --- |
| `WaitTdlibParameters` | `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` in the process environment (both required; the Keychain is not consulted) |
| `WaitPhoneNumber` | `TELEGRAM_PHONE` in the process environment, then the Keychain item with account `che-telegram-all-mcp` and service `TELEGRAM_PHONE` |
| `WaitPassword` | `TELEGRAM_2FA_PASSWORD` in the process environment, then the Keychain item with account `che-telegram-all-mcp` and service `TELEGRAM_2FA_PASSWORD` |

The client SHALL consult the Keychain only when the process environment does not provide the value, and SHALL NOT run the Keychain lookup on TDLib's update-callback thread. The `telegram-all` CLI opens the client with a source that never reads the Keychain, so for the CLI the process environment is the only source (PsychQuant/che-msg#96). The sync process of the `telegram-sync-process` capability opens the client without the auto-fire: for that client no row of the table SHALL apply, whatever the environment or the Keychain holds. It sets the parameters itself, and it sends no phone number and no 2FA password, because it opens TDLib again and again and each phone number sent makes Telegram send a login code. The plugin wrapper SHALL NOT export `TELEGRAM_PHONE` or `TELEGRAM_2FA_PASSWORD` into the server's environment; the binary reads them from the Keychain itself, only when TDLib asks for them.

When no source provides a credential, the client MUST NOT attempt auto-fire and MUST leave the state unchanged so that an explicit caller can supply the value via `auth_run` or the corresponding individual MCP tool.

While a Keychain lookup for the current state is in progress, or after it found a value that is being submitted, authorization SHALL NOT count as settled. Once the lookup finds no value, fails, or times out, authorization SHALL count as settled for that state.

#### Scenario: phone auto-fire when env var is present

- **WHEN** TDLib broadcasts `WaitPhoneNumber` AND `TELEGRAM_PHONE=+886912345678` is in the process environment
- **THEN** the client invokes `sendPhoneNumber("+886912345678")` through the coalesced path within the same callback handler turn, without consulting the Keychain

#### Scenario: phone auto-fire from the Keychain when the env var is missing

- **WHEN** TDLib broadcasts `WaitPhoneNumber` AND no `TELEGRAM_PHONE` is set AND the Keychain item `che-telegram-all-mcp` / `TELEGRAM_PHONE` holds `+886912345678`
- **THEN** the client reads the item outside the callback thread and invokes `sendPhoneNumber("+886912345678")` through the coalesced path

#### Scenario: the environment wins over the Keychain

- **WHEN** TDLib broadcasts `WaitPassword` AND `TELEGRAM_2FA_PASSWORD=from-env` is set AND the Keychain item `TELEGRAM_2FA_PASSWORD` holds `from-keychain`
- **THEN** the client invokes `sendPassword("from-env")` and makes no Keychain lookup

#### Scenario: phone auto-fire is skipped when no source has a value

- **WHEN** TDLib broadcasts `WaitPhoneNumber` AND no `TELEGRAM_PHONE` is set AND the Keychain has no `TELEGRAM_PHONE` item
- **THEN** the client makes no `setAuthenticationPhoneNumber` call; `authState` remains `waitingForPhoneNumber` until an explicit caller invokes `auth_run(phone: ...)` or `auth_send_phone(phone: ...)`

#### Scenario: authorization is not settled while the Keychain lookup runs

- **WHEN** TDLib broadcasts `WaitPassword` AND no `TELEGRAM_2FA_PASSWORD` is set AND the Keychain lookup has started but not finished
- **THEN** `authorizationIsSettled` returns false, so a client opened on demand keeps waiting instead of answering "Not authenticated"

##### Example: settled by lookup status

| State | Env value | Keychain lookup status | Auto-fire error | Settled |
| --- | --- | --- | --- | --- |
| `waitingForPassword` | none | in progress | no | false |
| `waitingForPassword` | none | found, being submitted | no | false |
| `waitingForPassword` | none | no value | no | true |
| `waitingForPassword` | none | found, submission failed | yes | true |
| `waitingForPhoneNumber` | `+886900000000` | not needed | no | false |
| `waitingForCode` | none | not needed | no | true |

#### Scenario: a Keychain lookup that times out leaves the state unchanged

- **WHEN** TDLib broadcasts `WaitPhoneNumber` AND no `TELEGRAM_PHONE` is set AND the Keychain lookup does not finish within its time limit
- **THEN** the client makes no `setAuthenticationPhoneNumber` call, `authState` remains `waitingForPhoneNumber`, and authorization counts as settled

#### Scenario: the wrapper does not export the phone number or the 2FA password

- **WHEN** the plugin wrapper starts the server AND the Keychain holds all four items `TELEGRAM_API_ID`, `TELEGRAM_API_HASH`, `TELEGRAM_PHONE` and `TELEGRAM_2FA_PASSWORD`
- **THEN** the server's environment contains `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` and contains neither `TELEGRAM_PHONE` nor `TELEGRAM_2FA_PASSWORD`

---
### Requirement: SMS verification code is never auto-fired from environment

The client SHALL NOT read the SMS verification code from any environment variable, file, or persistent storage, including the Keychain. The code MUST be supplied by an explicit caller invocation (`auth_run(code: ...)` or `auth_send_code(code: ...)`) in a single one-shot delivery.

#### Scenario: TELEGRAM_AUTH_CODE env var is intentionally not honored

- **WHEN** the process environment contains `TELEGRAM_AUTH_CODE=12345` AND TDLib broadcasts `WaitCode`
- **THEN** the client makes no `checkAuthenticationCode` call; `authState` remains `waitingForCode` until an explicit caller supplies the code

#### Scenario: the Keychain is never consulted for the SMS code

- **WHEN** TDLib broadcasts `WaitCode` OR a caller invokes `auth_run()` without arguments while `authState == waitingForCode`
- **THEN** the client performs no Keychain lookup of any item

---
### Requirement: `auth_run` MCP tool drives the state machine

The MCP server SHALL expose an `auth_run` tool that advances the authentication state machine by one step per invocation. Callers invoke `auth_run` repeatedly (with optional arguments `phone`, `code`, `password`) until `state == "ready"`. On each invocation the tool consults the current `authState` and either: (a) consumes the matching argument if provided, (b) otherwise uses the credential from the process environment, or, for the phone number and the 2FA password only, from the Keychain item the auto-fire chain reads, or (c) returns a structured `next_step` hint identifying which argument is required. The Keychain SHALL be consulted only when neither the argument nor the environment provides the value. Because the lookup runs without holding the client's lock, the tool SHALL read `authState` again after it and use the Keychain value only while that state still asks for the credential it was read for; otherwise it SHALL route on the new state without the value. When the step it takes leads to a state whose phone number or 2FA password is being looked up or sent from the Keychain, the tool SHALL wait, for at most 15 seconds, for authorization to settle before it answers, rather than answering with a `next_step` hint that asks the caller for that value.

#### Scenario: auth_run advances from waitingForCode when caller provides code

- **WHEN** `authState == waitingForCode` AND caller invokes `auth_run(code: "12345")`
- **THEN** the server invokes `checkAuthenticationCode("12345")` through the coalesced path; on success `authState` advances to `waitingForPassword` or `ready`

#### Scenario: auth_run returns next_step hint when required arg is missing

- **WHEN** `authState == waitingForCode` AND caller invokes `auth_run()` with no arguments
- **THEN** the response payload contains `next_step.required_args == ["code"]` and a human-readable hint identifying the phone number Telegram targeted

#### Scenario: auth_run is idempotent at ready state

- **WHEN** `authState == ready` AND caller invokes `auth_run()`
- **THEN** the server returns success with `next_step == null` and makes no TDLib call

#### Scenario: a Keychain value read after the state moved on is not sent

- **WHEN** `auth_run` is called with no arguments at `waitingForPassword`, starts a Keychain lookup, and the background auto-fire submits the password and the state becomes `ready` before the lookup returns
- **THEN** `auth_run` does not send the password again and answers from the `ready` state

#### Scenario: auth_run waits for a 2FA password the Keychain is about to send

- **WHEN** `auth_run(code:)` sends the login code, TDLib moves to `waitingForPassword`, the environment has no `TELEGRAM_2FA_PASSWORD`, and the background auto-fire is still looking the item up or sending it
- **THEN** `auth_run` waits, for at most 15 seconds, until authorization settles and answers with the state after the password was sent, instead of a `next_step` hint asking for `password`

#### Scenario: auth_run uses the Keychain when neither argument nor environment has the value

- **WHEN** `authState == waitingForPassword` AND caller invokes `auth_run()` AND no `TELEGRAM_2FA_PASSWORD` is set AND the Keychain item `TELEGRAM_2FA_PASSWORD` holds a value
- **THEN** the server invokes `sendPassword` with the Keychain value through the coalesced path

##### Example: source precedence

| Caller argument | Environment | Keychain | Value sent |
| --- | --- | --- | --- |
| `+886911111111` | `+886922222222` | `+886933333333` | `+886911111111` |
| none | `+886922222222` | `+886933333333` | `+886922222222` |
| none | none | `+886933333333` | `+886933333333` |
| none | none | none | nothing; `next_step.required_args == ["phone"]` |

---
### Requirement: `auth_status` response includes structured next-step hint

The MCP `auth_status` tool SHALL return a JSON response containing the current `state` (matching `TDLibClient.AuthState` raw value), a `next_step` field, a `last_error` field, a `keychain_lookup` field, and three sync fields:

- `connection_state`: the latest TDLib connection state name (for example `connectionStateReady`, `connectionStateUpdating`), or `null` when TDLib has reported none since it was opened;
- `unsynced_seconds`: the server's unsynced duration in whole seconds (time TDLib has been open since it last reported `connectionStateReady`, as defined by the `telegram-tdlib-lifecycle` capability);
- `sync_stalled`: `true` exactly when `state == ready`, the latest connection state is `connectionStateUpdating`, and the server's updating duration (as defined by the `telegram-tdlib-lifecycle` capability) is at least 120 seconds; otherwise `false`. Time without a network connection never makes a session stalled.

`keychain_lookup` SHALL be null except while TDLib waits for the phone number or the 2FA password and the last Keychain lookup for that state produced no value, as defined by the `telegram-auth-error-reporting` capability (PsychQuant/che-msg#95).

`next_step` SHALL be either: (a) `null` when `state == closed`, or when `state == ready` and `sync_stalled` is `false`; (b) when `state == ready` and `sync_stalled` is `true`, the object `{"tool": "logout", "required_args": [], "hint": <string>}` whose hint states how long TDLib has been updating without finishing, that a session invalidated by Telegram is the likely cause, that the user must be asked before calling `logout` (it resets the local session and a new login needs a code), and that the remedy is `logout` followed by `auth_run`; or (c) in every other state, a JSON object with `tool` (string identifying the recommended MCP tool to call next), `required_args` (array of argument names), and `hint` (human-readable string identifying any context the caller needs).

#### Scenario: next_step is null at ready while synced

- **WHEN** caller invokes `auth_status` AND `authState == ready` AND TDLib's latest connection state is `connectionStateReady`
- **THEN** the response is `{"state": "ready", "next_step": null, "last_error": null, "connection_state": "connectionStateReady", "unsynced_seconds": 0, "sync_stalled": false, "keychain_lookup": null}`

#### Scenario: next_step describes auth_run as the next tool

- **WHEN** caller invokes `auth_status` AND `authState == waitingForCode`
- **THEN** the response payload includes `"next_step": {"tool": "auth_run", "required_args": ["code"], "hint": "..."}` and `"sync_stalled": false`

#### Scenario: stalled sync at ready points to logout

- **WHEN** caller invokes `auth_status` AND `authState == ready` AND TDLib has stayed in `connectionStateUpdating` for 130 seconds (unsynced and updating durations both 130)
- **THEN** the response includes `"sync_stalled": true`, `"unsynced_seconds": 130`, `"connection_state": "connectionStateUpdating"`, and `"next_step": {"tool": "logout", "required_args": [], "hint": "..."}` whose hint says to ask the user first and names `logout` and then `auth_run`

#### Scenario: offline at ready is not stalled

- **WHEN** caller invokes `auth_status` AND `authState == ready` AND TDLib has reported `connectionStateWaitingForNetwork` for 300 seconds
- **THEN** the response includes `"sync_stalled": false`, `"unsynced_seconds": 300`, and `"next_step": null`

##### Example: response shape

| State | Connection state | unsynced_seconds | sync_stalled | next_step |
| --- | --- | --- | --- | --- |
| `waitingForParameters` (no env vars) | any | any | `false` | `{"tool": "auth_run", "required_args": ["api_id", "api_hash"], "hint": "..."}` |
| `waitingForPhoneNumber` (no env) | any | any | `false` | `{"tool": "auth_run", "required_args": ["phone"], "hint": "..."}` |
| `waitingForCode` | any | any | `false` | `{"tool": "auth_run", "required_args": ["code"], "hint": "..."}` |
| `waitingForPassword` (no env) | any | any | `false` | `{"tool": "auth_run", "required_args": ["password"], "hint": "..."}` |
| `ready` | `connectionStateReady` | 0 | `false` | `null` |
| `ready` | `connectionStateUpdating` | 60 | `false` | `null` |
| `ready` | `connectionStateUpdating` | 130 | `true` | `{"tool": "logout", "required_args": [], "hint": "..."}` |
| `ready` | `connectionStateWaitingForNetwork` | 300 | `false` | `null` |

---
### Requirement: Keychain credential lookup is bounded and keeps no copy

The client SHALL read a Keychain credential by running `/usr/bin/security find-generic-password` at that absolute path with the account `che-telegram-all-mcp`, the credential's service name and `-g`, and with no argument derived from caller input. With `-g`, `security` writes the item's attributes to standard output and its value to standard error as one `password:` line. The client SHALL read only that line: `password: "<text>"` gives the text between the outer quotes, and `password: 0x<hex>  "<escaped>"` gives the hex digits decoded as UTF-8. (`-w` is not used: it prints a value that contains any non-ASCII or control byte as bare hex, which cannot be told apart from an ASCII value made of hex digits, so a 2FA password such as `密碼` would be submitted as its hex.) The child process SHALL have its standard input connected to the null device, so it can never read the MCP server's standard input, and its standard output SHALL be discarded. A lookup SHALL finish within 10 seconds: when the child has not exited by then, the client SHALL terminate it and treat the credential as absent. Exit status 44 (item not found), any other non-zero exit status, an empty value, standard error with no `password:` line, with one in neither form, or with one not ended by a newline (the output may have been cut short), hex that is not valid UTF-8, and standard error longer than 64 KiB SHALL each be treated as absent. The value SHALL be used only for the submission it was read for: the client SHALL NOT keep it in a stored property, cache it, write it to a log or to standard error, or include it in an error message or a tool response. When a lookup times out, fails with an exit status other than 44, or exits 0 without a value it can read, the client SHALL write one line to standard error naming the credential and the reason, without the value.

#### Scenario: an item that does not exist is absent

- **WHEN** `/usr/bin/security` exits with status 44 for `TELEGRAM_PHONE`
- **THEN** the lookup reports absent and writes nothing to standard error

#### Scenario: a lookup that does not finish in time is terminated

- **WHEN** the child process for `TELEGRAM_2FA_PASSWORD` has not exited 10 seconds after it started (for example, a locked Keychain waiting for an unlock dialog)
- **THEN** the client terminates the child, the lookup reports that it timed out, the credential is treated as absent, and standard error receives one line naming `TELEGRAM_2FA_PASSWORD` and the time limit

##### Example: outcomes of a lookup

| Child's standard error, exit status | Lookup result | Client's standard error |
| --- | --- | --- |
| `password: "secret"`, exit 0 | found `secret` | nothing |
| `password: "end""`, exit 0 | found `end"` | nothing |
| `password: 0x636166C3A9  "caf\303\251"`, exit 0 | found `café` | nothing |
| `password: 0xE5AF86E7A2BC ` (no quoted tail: the value has no printable ASCII character), exit 0 | found `密碼` | nothing |
| `password: 0x610A62  "a\012b"`, exit 0 | found `a` newline `b` | nothing |
| `password: "6361"`, exit 0 | found `6361` (quoted text is never decoded) | nothing |
| `password: ` with nothing after it, exit 0 | absent | nothing |
| no `password:` line, exit 0 | absent (unavailable) | one line naming the credential and the reason |
| `password: 0x636166` with no newline after it (output cut short), exit 0 | absent (unavailable) | one line naming the credential and the reason |
| `password: 0x61ZZ  "aZZ"` or `password: secret` (neither form), exit 0 | absent (unavailable) | one line naming the credential and the reason |
| `password: 0xFF  "\377"`, exit 0 | absent (unavailable, not UTF-8) | one line naming the credential and the reason, not the value |
| exit 44 | absent | nothing |
| exit 51 | absent (unavailable) | one line naming the credential and exit status 51 |
| still running after 10 s | absent (timed out, child terminated) | one line naming the credential and the time limit |

#### Scenario: a non-ASCII value is read exactly

- **WHEN** a scratch keychain file holds `TELEGRAM_2FA_PASSWORD` with the value `密碼pässwörd` and the client reads it through `/usr/bin/security`
- **THEN** the lookup reports found with exactly `密碼pässwörd`

#### Scenario: the value never appears in any output

- **WHEN** a lookup finds `+886912345678` and the subsequent `sendPhoneNumber` call fails with a TDLib error
- **THEN** neither standard error, the recorded auto-fire error, the `auth_status` response, nor a textual description of the lookup result contains `+886912345678`

---
### Requirement: An automatic credential is claimed and handed to TDLib in one step

When the client sends the phone number or the 2FA password on its own (from the process environment or the Keychain), it SHALL take that state's claim for the value and either join the method's coalesced task already in flight or create that task and hand its request (`setAuthenticationPhoneNumber` or `checkAuthenticationPassword`) to TDLibKit, in one step under the lock that records authorization state changes. The step MUST NOT suspend, and a request it creates SHALL have been handed to TDLibKit before that lock is released. The automatic value SHALL keep going through the coalesced path: an explicit call of the same method (`auth_run`, `auth_send_phone`, `auth_send_password`, the CLI) SHALL create or join the method's coalesced task under the same lock, so an explicit call made after the step joins the automatic request and observes its outcome instead of sending a second request, and an explicit call made before the step while TDLib waits for that same credential makes the claim fail, so that state gets no automatic value. A state change the client records before the step SHALL make the claim fail and no request SHALL be handed over for that value; a state change recorded after the step finds the request already handed to TDLibKit. A state change that TDLib has made but whose update has not yet reached the client cannot be ordered by the client: TDLib then answers the request with an error, which the client SHALL handle like any failed automatic submission. The client SHALL NOT rely on TDLib receiving requests in the order they were handed to TDLibKit, because TDLibKit does not guarantee that requests handed over in sequence reach TDLib in that order.

#### Scenario: a state change right after the claim finds the request already handed over

- **WHEN** TDLib waits for the phone number, `TELEGRAM_PHONE=+886900000417` is in the process environment, and the client records the state `waitingForCode` at the first moment another caller can take the client lock after the auto-fire claimed the value
- **THEN** one `setAuthenticationPhoneNumber("+886900000417")` request was handed to TDLibKit while the state was still `waitingForPhoneNumber`, and none is handed over after the state change

#### Scenario: a state change during the hand-off waits for it

- **WHEN** the auto-fire is handing the 2FA password's `checkAuthenticationPassword` request to TDLibKit and another thread records a state change at that moment
- **THEN** the state change is recorded only after the request has been handed over

#### Scenario: a state change before the claim sends nothing

- **WHEN** TDLib waits for the 2FA password, the Keychain lookup for `TELEGRAM_2FA_PASSWORD` is running, and the client records a state change before the lookup returns a value
- **THEN** the claim fails and no `checkAuthenticationPassword` request is handed to TDLibKit for that value

#### Scenario: an explicit call after the claim joins the automatic request

- **WHEN** TDLib waits for the 2FA password, the auto-fire has claimed the stored password and handed its request to TDLibKit, and a caller then invokes `sendPassword` with another value before TDLib answers
- **THEN** TDLibKit receives exactly one `checkAuthenticationPassword` request (the stored value's) and the explicit caller observes that request's outcome

##### Example: order of events for one state

| Events in order | Requests handed to TDLibKit for the state | Explicit caller observes |
| --- | --- | --- |
| auto claim and hand-off, then state change recorded | 1 (automatic) | (no explicit call) |
| state change recorded, then auto claim | 0 | (no explicit call) |
| auto claim and hand-off, then explicit call of the same method | 1 (automatic) | the automatic request's outcome |
| explicit call of the same method, then auto claim | 1 (explicit) | its own request's outcome |

---
### Requirement: `auth_status` answers from the state file of the sync process

While the sync process holds TDLib, as the `telegram-sync-process` capability defines, `auth_status` SHALL return `isError: false` and the fields it has when the server uses its own TDLib, with `state`, `connection_state`, `unsynced_seconds` and `sync_stalled` taken from the state file (`state` is `waitingForParameters` while the file has no authorization state), `last_error` and `keychain_lookup` null, and one more field `sync_process`: an object with `pid`, `status`, `heartbeat_age_seconds` and `running`, which is false exactly when the sync process does not seem to run. The server SHALL NOT open TDLib for it.

`next_step` SHALL be, by the first row that applies:

| Case | `next_step` |
| --- | --- |
| the sync process does not seem to run | `auth_status`, with a hint that names the PID, says that the process holds TDLib without updating its state, and says to ask the user to end it and start it again |
| the status is `needs_login` | what it is when the server uses its own TDLib, with a hint that starts by saying that the sync process is about to release TDLib |
| `state` is not `ready` | `auth_status`, with a hint that says that the sync process is opening or closing TDLib and to call again in a few seconds |
| `sync_stalled` is true | `logout`, with the hint for a stalled session, which starts by saying that the sync process has to be ended first |
| otherwise | null |

For any other holder `auth_status` SHALL return the `tdlib_in_use` error.

#### Scenario: auth_status while the sync process holds TDLib

- **WHEN** `auth_status` is called while the sync process holds TDLib
- **THEN** the answer says how the sync process is doing, and no TDLib client is created in the server process

##### Example: answers by state

The sync process has PID 4242 and holds TDLib.

| Heartbeat | Status | `state` | Connection state | Updating seconds | `sync_stalled` | `running` | `next_step` tool |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 3 s ago | `syncing` | `ready` | `connectionStateReady` | 0 | false | true | null |
| 3 s ago | `syncing` | `ready` | `connectionStateUpdating` | 60 | false | true | null |
| 3 s ago | `syncing` | `ready` | `connectionStateUpdating` | 130 | true | true | `logout` |
| 3 s ago | `needs_login` | `waitingForPhoneNumber` | none | 0 | false | true | `auth_run` |
| 3 s ago | `stopped` | none in the file | none | 0 | false | true | `auth_status` |
| 400 s ago | `syncing` | `ready` | `connectionStateReady` | 0 | false | false | `auth_status` |
