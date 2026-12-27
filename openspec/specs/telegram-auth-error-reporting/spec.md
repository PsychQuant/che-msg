# telegram-auth-error-reporting Specification

## Purpose

Defines the contract for how `che-telegram-all-mcp` surfaces TDLib authentication errors to MCP callers (typically AI agents). Establishes structured error fields (`code: Int`, `message: String`) instead of opaque strings, codifies the TDLib-protocol-mandated silent-ignore rule for error code 406, and locks down the JSON decoder configuration that previously regressed (v0.2.0 lacked `.convertFromSnakeCase`, freezing `authState`). Out of scope: chat / message / contact operation error reporting — those have no formal contract yet.

## Requirements

### Requirement: Structured TDLib error propagation

The Telegram authentication client SHALL convert any `TDLibKit.Error` thrown by an authentication call (`setParameters`, `sendPhoneNumber`, `sendAuthCode`, `sendPassword`) into a `TDError.tdlibError` value that carries both the original numeric `code` (Int) and `message` (String) as separately addressable fields. The client MUST NOT stringify, truncate, or otherwise erase the original `code` or `message` before propagation.

#### Scenario: TDLib returns FLOOD_WAIT during phone submission

- **WHEN** `sendPhoneNumber("+886912345678")` is called and TDLib returns `Error{code: 420, message: "FLOOD_WAIT_30"}`
- **THEN** the client throws `TDError.tdlibError` with `code == 420` and `message == "FLOOD_WAIT_30"`, both retrievable as discrete values

##### Example: error mapping

| TDLibKit.Error           | TDError.tdlibError                        |
| ------------------------ | ----------------------------------------- |
| `code: 420, msg: "FLOOD_WAIT_30"` | `code: 420, message: "FLOOD_WAIT_30"` |
| `code: 400, msg: "PHONE_CODE_INVALID"` | `code: 400, message: "PHONE_CODE_INVALID"` |
| `code: 500, msg: "Internal"`     | `code: 500, message: "Internal"`           |


<!-- @trace
source: improve-tdlib-auth-error-handling
updated: 2026-04-25
code:
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibAuthErrorTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ErrorResponses.swift
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthErrorResponseTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONDecoderRegressionTests.swift
-->

---
### Requirement: TDLib error code 406 silent-ignore rule

When a `TDLibKit.Error` thrown by an authentication call has `code == 406`, the client SHALL NOT propagate the error to the caller. The client MUST treat the call as silently completed and MUST NOT display, log to user-facing output, or process the `message` field. This requirement reflects the TDLib protocol contract documented in `Sources/TDLibKit/Generated/Models/Error.swift`: "If the error code is 406, the error message must not be processed in any way and must not be displayed to the user."

#### Scenario: code 406 returned during setParameters

- **WHEN** `setParameters(apiId: <id>, apiHash: <hash>)` is called and TDLib returns `Error{code: 406, message: <any>}`
- **THEN** the client returns normally without throwing, and no `TDError` value carrying code 406 is observable to any caller

#### Scenario: code 406 distinguished from other 4xx codes

- **WHEN** TDLib returns `Error{code: 400, message: "ANY"}`
- **THEN** the client throws `TDError.tdlibError(code: 400, message: "ANY")` — only code 406 triggers silent-ignore


<!-- @trace
source: improve-tdlib-auth-error-handling
updated: 2026-04-25
code:
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibAuthErrorTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ErrorResponses.swift
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthErrorResponseTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONDecoderRegressionTests.swift
-->

---
### Requirement: MCP response error serialization

The MCP server SHALL serialize `TDError.tdlibError(code:message:)` raised by an authentication tool handler as a structured JSON content payload that includes the discrete `code` and `message` fields. The MCP response MUST set `isError: true`. The structured payload MUST be a JSON object with at minimum the fields `type` (string identifying the error class), `code` (integer), and `message` (string).

#### Scenario: auth_send_phone surfaces FLOOD_WAIT to caller

- **WHEN** `auth_send_phone` tool is invoked and the underlying client throws `TDError.tdlibError(code: 420, message: "FLOOD_WAIT_30")`
- **THEN** the MCP response has `isError == true` and contains a JSON content block with `{"type": "tdlib_error", "code": 420, "message": "FLOOD_WAIT_30"}`

##### Example: MCP response shape

- **GIVEN** auth tool throws `TDError.tdlibError(code: 420, message: "FLOOD_WAIT_30")`
- **WHEN** the server formats the MCP response
- **THEN** the response payload contains `{"type": "tdlib_error", "code": 420, "message": "FLOOD_WAIT_30"}` and `isError` is `true`


<!-- @trace
source: improve-tdlib-auth-error-handling
updated: 2026-04-25
code:
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibAuthErrorTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ErrorResponses.swift
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthErrorResponseTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONDecoderRegressionTests.swift
-->

---
### Requirement: JSONDecoder snake_case invariant for TDLib updates

The `TDLibClient` SHALL configure the `JSONDecoder` used to decode TDLib `Update` broadcast payloads with `keyDecodingStrategy = .convertFromSnakeCase`. This configuration is a regression-protected invariant: a unit test MUST verify that a representative snake_case payload (`updateAuthorizationState` carrying `authorization_state`) decodes successfully through the client's update decode path.

#### Scenario: snake_case authorization update decodes

- **WHEN** the update decode path receives JSON `{"@type":"updateAuthorizationState","authorization_state":{"@type":"authorizationStateWaitTdlibParameters"}}`
- **THEN** the decoder produces an `Update.updateAuthorizationState` value whose `authorizationState` field is `.authorizationStateWaitTdlibParameters`, with no thrown error


<!-- @trace
source: improve-tdlib-auth-error-handling
updated: 2026-04-25
code:
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibAuthErrorTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ErrorResponses.swift
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthErrorResponseTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONDecoderRegressionTests.swift
-->

---
### Requirement: Auto-fire failure surfacing via auth_status

When an auto-fire authentication path (setting the TDLib parameters from the environment, or sending the phone number or the 2FA password from the environment or the Keychain) catches a `TDError.tdlibError(code:message:)` thrown by the underlying TDLib request, the client SHALL retain the most recent such error in a lock-protected `lastAutoFireError` field, and the MCP `auth_status` tool SHALL serialize that error in its `last_error` response field as a structured payload with the same `{type, code, message}` shape used elsewhere in this capability. The error SHALL NOT contain the value that was sent.

When a new auto-fire attempt begins (the next TDLib state-machine event triggers a fresh auto-fire path, including one that first looks the value up in the Keychain), the client MUST clear `lastAutoFireError` before invoking the new TDLib request, so that callers do not observe stale errors from prior attempts.

When `authState` advances to `ready`, `lastAutoFireError` MUST be cleared.

#### Scenario: FLOOD_WAIT during auto-fire surfaces in auth_status

- **WHEN** the auto-fire of the phone number catches `TDError.tdlibError(code: 420, message: "FLOOD_WAIT_30")` AND a caller subsequently invokes `auth_status`
- **THEN** the `auth_status` response includes `"last_error": {"type": "tdlib_error", "code": 420, "message": "FLOOD_WAIT_30"}`

#### Scenario: a wrong 2FA password from the Keychain surfaces in auth_status

- **WHEN** the auto-fire sends the 2FA password read from the Keychain and TDLib rejects it with `TDError.tdlibError(code: 400, message: "PASSWORD_HASH_INVALID")`
- **THEN** `auth_status` reports that error in `last_error`, the response does not contain the password, and authorization counts as settled (nothing more is on its way)

#### Scenario: last_error clears when fresh auto-fire begins

- **WHEN** a previous auto-fire failure left `lastAutoFireError` populated AND TDLib broadcasts a new state that triggers a fresh auto-fire path
- **THEN** the new auto-fire path clears `lastAutoFireError` before issuing the TDLib request, so that a concurrent `auth_status` call does not observe the stale value

#### Scenario: code 406 silent-ignore does not populate last_error

- **WHEN** an auto-fire path catches `TDLibKit.Error{code: 406, ...}` and applies the protocol-mandated silent-ignore rule (defined in this capability's existing requirements)
- **THEN** `lastAutoFireError` remains unchanged — code 406 is not a user-surfaceable error

---
### Requirement: Authentication scope of structured error contract

The requirements "Structured TDLib error propagation", "TDLib error code 406 silent-ignore rule" and "MCP response error serialization" SHALL apply to the authentication methods of the TDLib client: `setParameters`, `sendPhoneNumber`, `sendAuthCode`, and `sendPassword`. Every other request of the client (chat operations, message operations, contact lookups, group management, read state, the archive's requests) SHALL follow "Every TDLib request reports TDLib's code and message", which keeps the code and the message the same way and differs only for code 406: such a request fails with an empty message instead of completing silently.

#### Scenario: chat operation errors follow the general requirement

- **WHEN** `getChats(limit: 50)` throws a TDLib error with code 406
- **THEN** it throws `TDError.tdlibError(code: 406, message: "")`; only the four authentication methods complete silently on code 406

---
### Requirement: Every TDLib request reports TDLib's code and message

Every TDLib request that the TDLib client sends, other than the requests of the four authentication methods (`setParameters`, `sendPhoneNumber`, `sendAuthCode`, `sendPassword`), SHALL convert a `TDLibKit.Error` into `TDError.tdlibError(code:message:)` carrying TDLib's numeric `code` and its `message` unchanged. This covers chat, message, contact and group requests, every page of a paged history read, the `getChat` requests inside `getChats` and `searchChats`, the archive's history, message and download requests, and the requests that make an unseen chat known (defined by the `telegram-all-lib` capability). When the code is 406 the request SHALL still fail, with `TDError.tdlibError(code: 406, message: "")`: the caller needs a result it did not get, and the message must not be shown. An error that is not a `TDLibKit.Error` (for example `TDError.sessionClosed` or `TDError.notAuthenticated`) SHALL pass through unchanged.

The MCP server SHALL report such an error with which a tool ends as a JSON content block `{"type": "tdlib_error", "code": <int>, "message": <string>}` with `isError: true`, and the `telegram-all` CLI SHALL print `TDLib error <code>: <message>`. Neither SHALL report a TDLib error as `TDLibKit.Error error <n>` or in any other form that drops the code or the message (PsychQuant/che-msg#71). This applies when a tool ends with the error. Where a tool goes on after a TDLib error, the requirement of that tool says so and says what its answer holds; for example, `create_group` answers with the chat id and a `note` when the new group cannot be read back ("create_group reports a group it could not read back" in the `telegram-all-lib` capability, PsychQuant/che-msg#172).

#### Scenario: a read reports TDLib's error with its code

- **WHEN** `get_user` is called and TDLib answers the request with `Error{code: 400, message: "User not found"}`
- **THEN** the MCP response has `isError == true` and the content `{"type": "tdlib_error", "code": 400, "message": "User not found"}`

#### Scenario: code 406 from a read is reported without its message

- **WHEN** a page request of `get_chat_history` is answered with `Error{code: 406, message: <any>}`
- **THEN** the client throws `TDError.tdlibError(code: 406, message: "")` and the MCP response is `{"type": "tdlib_error", "code": 406, "message": ""}` with `isError == true`

#### Scenario: a client error passes through

- **WHEN** a chat request is made while TDLib is closing
- **THEN** the client throws `TDError.sessionClosed`, not a `tdlib_error`

#### Scenario: no request bypasses the conversion

- **WHEN** the sources of `TelegramAllLib` are read
- **THEN** every line of code that sends a request through `openClient` either wraps it in the conversion or is one of the four authentication requests

##### Example: conversion per request kind

| Request | TDLibKit.Error | Thrown |
| ------- | -------------- | ------ |
| `getUser` | `code: 400, message: "User not found"` | `tdlibError(code: 400, message: "User not found")` |
| `getChatHistory` page | `code: 429, message: "Too Many Requests: retry after 30"` | `tdlibError(code: 429, message: "Too Many Requests: retry after 30")` |
| `sendMessage` | `code: 406, message: "internal"` | `tdlibError(code: 406, message: "")` |
| `setAuthenticationPhoneNumber` | `code: 406, message: "internal"` | nothing (authentication rule) |

---
### Requirement: Keychain lookup outcome is reported without the value

When TDLib waits for the phone number or the 2FA password and the last Keychain lookup for that state produced no value, the MCP `auth_status` and `auth_run` responses SHALL include a `keychain_lookup` object `{"credential": "phone" | "password", "outcome": "not_stored" | "timed_out" | "unavailable"}`: `not_stored` when the item does not exist or is empty, `timed_out` when the lookup ran out of time (for example a locked Keychain), and `unavailable` when the lookup failed or its output could not be read. In every other case `keychain_lookup` SHALL be null. The outcome of a lookup SHALL apply only to the state it was started for: a state change SHALL clear it, and a later lookup for the same state, by the background auto-fire or by `auth_run`, SHALL replace it (a lookup that finds a value clears it). The object SHALL NOT contain the value, the output of `security`, or its exit status.

While TDLib waits for the 2FA password, the `next_step.hint` SHALL first tell the caller how to store the password in the Keychain or unlock it and then call `auth_run` again, and SHALL say that passing `password` as an argument sends it through the conversation. When `keychain_lookup` is not null, the hint for that credential SHALL begin with the outcome in words.

#### Scenario: a locked Keychain is reported as timed out

- **WHEN** TDLib waits for the 2FA password, no environment value is set, and the Keychain lookup runs out of time
- **THEN** `auth_status` returns `"keychain_lookup": {"credential": "password", "outcome": "timed_out"}` and a `next_step.hint` that begins by saying the Keychain did not answer in time and names a locked Keychain as the likely cause

#### Scenario: a state change clears the outcome

- **WHEN** a phone-number lookup reported `not_stored` and the caller then sends the phone number, so TDLib moves to waiting for the code
- **THEN** `auth_status` returns `"keychain_lookup": null`

#### Scenario: auth_run's own lookup replaces the outcome

- **WHEN** the background lookup for the 2FA password reported `timed_out`, the user unlocks the Keychain, and `auth_run` without arguments finds the password
- **THEN** `auth_run` sends the password and its response does not report `timed_out`

#### Scenario: the hint puts the Keychain first

- **WHEN** TDLib waits for the 2FA password and no lookup outcome is recorded
- **THEN** `next_step.required_args` is `["password"]` and `next_step.hint` names the Keychain item before it mentions the `password` argument, and says that the argument passes through the conversation

##### Example: outcome per lookup result

| Lookup result | `keychain_lookup.outcome` |
| ------------- | ------------------------- |
| item missing or empty | `not_stored` |
| no answer within the limit | `timed_out` |
| `security` failed or unreadable output | `unavailable` |
| value found | (field is null) |
