## MODIFIED Requirements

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
