## Purpose

One resident process, `telegram-all sync run`, is the only long-lived holder of the account's TDLib database. It keeps the database up to date and says in a small state file how it is doing, so that every other process can read the database without opening TDLib and can tell how current it is.

### Terms

- The sync process: a process that runs `telegram-all sync run`.
- The state file: `che-telegram-all-mcp.tdlib.sync.json`, in the directory of the TDLib lock's owner file (`~/.cache`).
- The sync process holds TDLib when the TDLib lock is held by the process whose PID the state file names. In every other case, including when there is no state file, nothing in this capability changes how other processes behave.
- The sync process does not seem to run when it holds TDLib and its last heartbeat is more than 60 seconds old. An age is never negative: a heartbeat dated later than now counts as 0 seconds old.

## ADDED Requirements

### Requirement: The state file says how the sync process is doing

The sync process SHALL write the state file as one JSON object with exactly these fields:

| Field | Value |
| --- | --- |
| `pid` | the PID of the sync process |
| `status` | `syncing`, `waiting`, `needs_login` or `stopped` |
| `tdlib_version`, `tdlib_commit` | the version and commit hash of the TDLib linked into the sync process |
| `user_version` | the `user_version` of `db.sqlite`, read once TDLib is authorized; null before that, or when it cannot be read |
| `authorization_state` | the authorization state as `auth_status` names it; null while the process has not opened TDLib |
| `connection_state` | the last TDLib connection state; null when TDLib is closed or has reported none |
| `unsynced_seconds`, `updating_seconds` | the durations the `telegram-tdlib-lifecycle` capability defines, measured in the sync process |
| `heartbeat_at` | when the file was written, in Unix seconds |

The file SHALL have the permissions 0600. It SHALL be written to a temporary file in the same directory and renamed over the old one, so a reader sees either the old content or the new one. It SHALL NOT contain a credential, a phone number, a name or a message. A write that fails SHALL be reported on standard error and SHALL NOT end the sync process. A reader SHALL treat a file that is missing, or that it cannot decode, as no state file.

#### Scenario: State file written

- **WHEN** the sync process writes its state
- **THEN** the file has the fields above and the permissions 0600, whatever permissions an older file had, and no temporary file is left

##### Example: a synced process

- **GIVEN** a sync process with PID 4242 and TDLib 1.8.60 (commit `cb863c16`), authorized and synced, writing at Unix time 1800000000
- **WHEN** it writes the state file over an older one with the permissions 0644
- **THEN** the file is `{"authorization_state":"ready","connection_state":"connectionStateReady","heartbeat_at":1800000000,"pid":4242,"status":"syncing","tdlib_commit":"cb863c16","tdlib_version":"1.8.60","unsynced_seconds":0,"updating_seconds":0,"user_version":14}` with the permissions 0600, and it is the only new file in the directory

#### Scenario: Heartbeat too old

- **WHEN** a reader judges the heartbeat of a sync process that holds TDLib
- **THEN** the sync process does not seem to run once the heartbeat is more than 60 seconds old

##### Example: the age of a heartbeat

| Heartbeat at | Now | Age | Seems to run |
| --- | --- | --- | --- |
| 1000 | 1000 | 0 | yes |
| 1000 | 1060 | 60 | yes |
| 1000 | 1061 | 61 | no |
| 1000 | 990 | 0 | yes |

#### Scenario: State file that does not count

- **WHEN** a process asks whether the sync process holds TDLib
- **THEN** it does only when the lock is held by the process the state file names

##### Example: who holds TDLib

| Lock held by | State file | The sync process holds TDLib |
| --- | --- | --- |
| 4242 | names 4242 | yes |
| 4242 | names 5151 | no |
| 4242 | missing | no |
| 4242 | not JSON | no |
| nobody | names 4242 | no |

### Requirement: The sync process keeps TDLib open

The sync process SHALL take the `TDLibProcessLock` before it opens TDLib, and SHALL keep TDLib open without an idle close for as long as TDLib is authorized. While it holds TDLib it SHALL write the state file at least every 10 seconds, with the status `syncing`. While another process holds TDLib it SHALL open nothing, SHALL try again every 10 seconds, and SHALL write the status `waiting`, except when the state file names the process that holds TDLib: then another sync process is running, and its state file SHALL be left unchanged.

#### Scenario: A session holds TDLib when the sync process starts

- **WHEN** the sync process starts while a session holds TDLib, and the session later releases it
- **THEN** the sync process opens nothing until then, and opens TDLib at its next try

##### Example: two tries before the lock is free

- **GIVEN** a session holds the lock while the sync process makes its first two tries
- **WHEN** the sync process runs, and the lock is free at the third try
- **THEN** TDLib is opened once, at the third try, 20 seconds after the first, and the status is `waiting`, `waiting`, `syncing`

#### Scenario: Heartbeat while TDLib is held

- **WHEN** the sync process has held TDLib for some time
- **THEN** each write of the state file has a new heartbeat time and the current connection state

##### Example: a connection that comes up

- **GIVEN** an authorized TDLib that reports `connectionStateUpdating` at first and `connectionStateReady` from the second write on
- **WHEN** the sync process runs for 30 seconds
- **THEN** its heartbeats are 10 seconds apart, the connection states are `connectionStateUpdating` and then `connectionStateReady`, and TDLib was opened once and not closed

#### Scenario: A second sync process

- **WHEN** a second sync process starts while the first one holds TDLib
- **THEN** the state file still names the first one, also after the second one ends

##### Example: the first one's file is left alone

- **GIVEN** a state file with PID 4242, which holds the lock
- **WHEN** a sync process with PID 5151 makes three tries and is then ended
- **THEN** the state file is byte for byte the one PID 4242 wrote

### Requirement: The sync process releases TDLib while a login is needed

When TDLib is open and its authorization is anything but ready, once TDLib has had up to 60 seconds to get past the states in which it asks for its parameters or closes, the sync process SHALL write the status `needs_login`, close TDLib and release the lock, so that a session or a `telegram-all` command can log in. The same SHALL happen when TDLib stops being authorized later on. The sync process SHALL NOT send a phone number, a code or a 2FA password on its own, also when its environment or the Keychain has one. It SHALL open TDLib again 300 seconds after it released it, and SHALL go on writing its heartbeat in between.

A TDLib that cannot be opened, for example because no API credentials were found, SHALL be treated the same way, with the authorization state `waitingForParameters`; the reason SHALL be written to standard error.

#### Scenario: Not logged in

- **WHEN** TDLib asks for a phone number
- **THEN** the sync process closes TDLib, then releases the lock, and tries again 300 seconds later

##### Example: a login made in the meantime

- **GIVEN** a TDLib that asks for a phone number the first time it is opened and is authorized the second time
- **WHEN** the sync process runs
- **THEN** TDLib is closed while the lock is still held, the lock is free afterwards, the status is `needs_login` with the authorization state `waitingForPhoneNumber` and a heartbeat every 10 seconds, TDLib is opened again 300 seconds later, and the status is then `syncing`

#### Scenario: The account is logged out while the sync process runs

- **WHEN** an authorized TDLib reports that it has closed or asks for a phone number
- **THEN** the sync process releases TDLib and writes `needs_login`

##### Example: TDLib closes itself

- **GIVEN** a sync process with an authorized TDLib
- **WHEN** TDLib's authorization state becomes `closed`
- **THEN** at the next heartbeat the status is `needs_login` and the lock is free

#### Scenario: No credentials are sent

- **WHEN** the client the sync process opens enters a state that asks for the phone number or the 2FA password
- **THEN** it sends nothing and looks nothing up

##### Example: values that are there and are not used

- **GIVEN** `TELEGRAM_PHONE` and `TELEGRAM_2FA_PASSWORD` set in the environment
- **WHEN** a client opened without automatic sign-in enters `waitingForPhoneNumber` or `waitingForPassword`
- **THEN** its plan is to do nothing, while the plan of the server's client is to send the value

### Requirement: The sync process ends with TDLib closed

On SIGTERM or SIGINT the sync process SHALL stop waiting, close TDLib, release the lock, write the status `stopped`, and end with the exit status 0. It SHALL write `stopped` only when the state file does not name another process that holds TDLib. When TDLib does not report that it has closed within 30 seconds, the sync process SHALL say so on standard error and end with the exit status 1; the lock is then released by the end of the process.

#### Scenario: Ended while TDLib is open

- **WHEN** the sync process is told to end while it holds TDLib
- **THEN** TDLib closes first, then the lock is released, and the state file says `stopped`

##### Example: a clean end and a close that hangs

| When it is told to end | TDLib closes | State file | Exit status |
| --- | --- | --- | --- |
| holding TDLib | yes | `stopped`, no connection state | 0 |
| holding TDLib | not within 30 s | `stopped` | 1 |
| waiting for the lock | not open | `stopped` | 0 |

#### Scenario: Signals

- **WHEN** a running sync process receives SIGTERM or SIGINT
- **THEN** it ends as above instead of being terminated by the signal

##### Example: each signal ends the wait

- **GIVEN** an operation that waits until it is cancelled
- **WHEN** the process sends itself SIGTERM, and in a second run SIGINT
- **THEN** the operation is cancelled each time and the process goes on

### Requirement: API credentials of the sync process

The sync process SHALL take `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` from its environment when both are there and the API ID is a whole number, and otherwise both from the Keychain items of the same names (account `che-telegram-all-mcp`), read under the rules the `telegram-auth-coordination` capability sets for a Keychain lookup. It SHALL look them up each time it opens TDLib, and SHALL NOT write them to a file, a log or standard error. When one of them is missing or cannot be read, the sync process SHALL NOT open TDLib and SHALL name the item and the reason on standard error.

The server's own Keychain source SHALL remain limited to the phone number and the 2FA password: the API credentials are a separate type, which only the sync process asks for.

#### Scenario: Started without the variables

- **WHEN** the sync process opens TDLib and its environment has no API credentials
- **THEN** it uses the ones in the Keychain

##### Example: where the credentials come from

| Environment | Keychain | Result |
| --- | --- | --- |
| ID `11`, hash `env-hash` | not asked | 11 and `env-hash` |
| none | ID `22`, hash `stored-hash` | 22 and `stored-hash` |
| ID `11` only | ID `22`, hash `stored-hash` | 22 and `stored-hash` |
| ID `abc`, hash `env-hash` | ID `22`, hash `stored-hash` | 22 and `stored-hash` |
| none | no ID | an error that names `TELEGRAM_API_ID` and says it is not stored |
| none | ID `22`, hash times out | an error that names `TELEGRAM_API_HASH` and says that the Keychain did not answer |
| none | ID `abc` | an error that names `TELEGRAM_API_ID` and says it is not a number, without the value |

### Requirement: Messages name the sync process as the holder

A message of the server or of `telegram-all` that says TDLib is in use SHALL say so when the holder is the sync process, and SHALL say that the sync process keeps TDLib until it is ended, instead of advising to wait for it.

#### Scenario: A command while the sync process holds TDLib

- **WHEN** a `telegram-all` command or a tool that needs TDLib is used while the sync process holds TDLib
- **THEN** the message names the sync process and its PID and says how to end it

##### Example: the two messages

- **GIVEN** a sync process with PID 4242 that holds TDLib
- **WHEN** `send_message` is called, and a `telegram-all` command is run
- **THEN** both messages contain `the sync process (PID 4242)` and `telegram-all sync run`, and neither contains `idle timeout`

### Requirement: Two archive requests are handed to the sync process

While the sync process holds TDLib, it SHALL serve a Unix domain socket in the directory of the state file, with the permissions 0600. For each connection it SHALL check with the operating system that the peer has its own user ID, and SHALL close the connection without reading from it otherwise. The socket SHALL accept exactly two kinds of request, both with typed fields: an archive request, with the parameters of `archive_chat_to_markdown`, and a media request, with those of `download_message_media`. Any other kind SHALL be answered with an error and SHALL have no effect; there is no request that names a tool.

The sync process SHALL run a request with its own TDLib, under the rules of the `telegram-chat-archive` capability, and SHALL answer with the tool's own result or error. A request SHALL NOT be cut off because it takes long. While a request runs, heartbeats SHALL go on. On SIGTERM or SIGINT the sync process SHALL accept no new request, and SHALL close TDLib only when the running requests have ended or 30 seconds have passed.

#### Scenario: A request of another kind

- **WHEN** the socket receives something other than the two requests
- **THEN** it answers with an error and nothing is sent to Telegram

##### Example: what the socket accepts

| Request | Answer |
| --- | --- |
| archive, chat 777, output directory, bookmark 9000 | the manifest, with `source: "tdlib"` |
| media, chat 777, message 5, output directory | the media result |
| a request that names `send_message` | an error that says the kind is unknown |
| not JSON | an error that says the request cannot be read |

#### Scenario: A peer with another user ID

- **WHEN** a process of another user connects
- **THEN** the connection is closed and no request is read

##### Example: only the owner

- **GIVEN** a peer check that reports user ID 502 while the sync process runs as 501
- **WHEN** the peer sends an archive request
- **THEN** it gets no answer and no archive runs

#### Scenario: A long archive

- **WHEN** an archive request runs longer than several heartbeats
- **THEN** its answer arrives when it is done, and the state file's heartbeat went on meanwhile

##### Example: an archive of 90 seconds

- **GIVEN** an archive that takes 90 seconds of the injected clock
- **WHEN** the server hands it over
- **THEN** the server returns the manifest, and the state file was written at least 9 times in between

### Requirement: The sync process runs as a launchd user agent

`telegram-all sync install` SHALL write a launchd user agent that runs `telegram-all sync run` at login and starts it again when it ends, and SHALL load it. The agent's property list SHALL name the `telegram-all` executable by its absolute path, SHALL give the process at least 40 seconds to end, and SHALL contain no credential and no environment variable. `telegram-all sync uninstall` SHALL unload the agent and remove its property list, and SHALL leave the TDLib database and the login unchanged. `telegram-all sync status` SHALL say whether the agent is installed and what the state file says, and SHALL open nothing.

#### Scenario: Property list

- **WHEN** the property list is made
- **THEN** it runs the given executable with `sync run` and contains no secret

##### Example: the property list of an installed command

- **GIVEN** the executable `/opt/bin/telegram-all`, and an environment that has `TELEGRAM_API_HASH` set to `env-hash`
- **WHEN** the property list is made
- **THEN** its program arguments are `/opt/bin/telegram-all`, `sync`, `run`, it has no environment variables, its exit timeout is 40, and `env-hash` does not occur in it

#### Scenario: Status

- **WHEN** the user runs `telegram-all sync status`
- **THEN** the output says whether the agent is installed, the status, and how old the heartbeat is

##### Example: what status says

| Agent | State file | Output says |
| --- | --- | --- |
| not installed | missing | not installed, no state file |
| installed | `syncing`, heartbeat 3 s ago, `connectionStateReady` | installed, syncing, 3 s, connectionStateReady |
| installed | `needs_login` | installed, a login is needed, and how to log in |
| installed | `syncing`, heartbeat 400 s ago | installed, does not seem to run, 400 s |
