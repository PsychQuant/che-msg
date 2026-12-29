## ADDED Requirements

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
| 3 s ago | `waiting` | none in the file | none | 0 | false | true | `auth_status` |
| 400 s ago | `syncing` | `ready` | `connectionStateReady` | 0 | false | false | `auth_status` |

## MODIFIED Requirements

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
