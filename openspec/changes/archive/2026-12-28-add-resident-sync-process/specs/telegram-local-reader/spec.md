## ADDED Requirements

### Requirement: Results say how current the sync process is

While the sync process holds TDLib, the source note of a reader result SHALL name it as the sync process with its PID, and SHALL contain one line, starting with `sync process:`, that gives the age of its last heartbeat and the connection state. When TDLib is not synced there, the line SHALL also say for how long. When the sync process does not seem to run, the line SHALL say so and that messages sent since the last heartbeat can be missing. The note SHALL keep every line the requirement "Reader marks its results as coming from the local cache" asks for. For any other holder the note SHALL be unchanged.

#### Scenario: Source note while the sync process holds TDLib

- **WHEN** `get_chats` is answered by the reader while the sync process holds TDLib
- **THEN** the source note says how old the heartbeat is and what the connection state is

##### Example: the line for each state

The sync process has PID 4242.

| Heartbeat | Connection state | Unsynced seconds | Line |
| --- | --- | --- | --- |
| 3 s ago | `connectionStateReady` | 0 | `sync process: heartbeat 3 s ago, connectionStateReady` |
| 3 s ago | `connectionStateUpdating` | 45 | `sync process: heartbeat 3 s ago, connectionStateUpdating, not synced for 45 s` |
| 3 s ago | none | 1 | `sync process: heartbeat 3 s ago, no connection state reported yet, not synced for 1 s` |
| 400 s ago | `connectionStateReady` | 0 | `sync process: it does not seem to run (last heartbeat 400 s ago), so messages sent since then can be missing` |
| state file names another PID | any | any | no such line |

## MODIFIED Requirements

### Requirement: Reader accepts only verified TDLib versions

The local reader SHALL check the TDLib version and the SQLite `user_version` before reading and SHALL proceed only for TDLib 1.8.60 (commit `cb863c16`) and its SQLite `user_version`. The TDLib version it checks SHALL be the writer's: while the sync process holds TDLib, as the `telegram-sync-process` capability defines, the version and commit in its state file; otherwise the version and commit of the TDLib linked into the reading process. The `user_version` SHALL always be read from `db.sqlite` itself. For any other version it SHALL return `local_reader_unavailable` with reason `unsupported_tdlib_version` and SHALL NOT return partial results.

#### Scenario: Unknown SQLite user_version

- **WHEN** `db.sqlite` reports a `user_version` that differs from the verified value
- **THEN** the reader returns `{"type":"local_reader_unavailable","reason":"unsupported_tdlib_version","message":...}` with `isError: true`

#### Scenario: The writer's TDLib version decides

- **WHEN** the sync process holds TDLib and its state file names a TDLib version
- **THEN** the reader checks that version instead of its own

##### Example: whose version is checked

The reading process is linked with the verified TDLib 1.8.60 (commit `cb863c16`).

| Lock held by | State file | Result |
| --- | --- | --- |
| 4242 | PID 4242, TDLib 1.8.60, commit `cb863c16` | the reader answers |
| 4242 | PID 4242, TDLib 1.8.61, commit `0123abcd` | `unsupported_tdlib_version`, with a message that names 1.8.61 and the process that holds the database |
| 4242 | PID 4242, TDLib 1.8.60, commit `0123abcd` | `unsupported_tdlib_version` |
| 4242 | PID 5151, TDLib 1.8.61, commit `0123abcd` | the reader answers |
| 4242 | none | the reader answers |
