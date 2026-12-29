# telegram-sync-process Specification

## Purpose

One resident process, `telegram-all sync run`, is the only long-lived holder of the account's TDLib database. It keeps the database up to date and says in a small state file how it is doing, so that every other process can read the database without opening TDLib and can tell how current it is.

### Terms

- The sync process: a process that runs `telegram-all sync run`.
- The state file: `che-telegram-all-mcp.tdlib.sync.json`, in the directory of the TDLib lock's owner file (`~/.cache`).
- The sync process holds TDLib when the TDLib lock is held by the process whose PID the state file names. In every other case, including when there is no state file, nothing in this capability changes how other processes behave.
- The sync process does not seem to run when it holds TDLib and its last heartbeat is more than 60 seconds old. An age is never negative: a heartbeat dated up to 60 seconds later than now counts as 0 seconds old. One dated later than that, or with a value that is no point in time, counts as too old.

## Requirements

### Requirement: The state file says how the sync process is doing

The sync process SHALL write the state file as one JSON object with exactly these fields:

| Field | Value |
| --- | --- |
| `pid` | the PID of the sync process |
| `status` | `syncing`, `needs_login` or `stopped` |
| `tdlib_version`, `tdlib_commit` | the version and commit hash of the TDLib linked into the sync process |
| `user_version` | the `user_version` of `db.sqlite`, read once TDLib is authorized; null before that, or when it cannot be read |
| `authorization_state` | the authorization state as `auth_status` names it; null when the status is `stopped` |
| `connection_state` | the last TDLib connection state; null when the status is not `syncing`, or TDLib has reported none |
| `unsynced_seconds`, `updating_seconds` | the durations the `telegram-tdlib-lifecycle` capability defines, measured in the sync process |
| `heartbeat_at` | when the file was written, in Unix seconds |

The sync process SHALL write the file only while it holds the TDLib lock: `needs_login` and `stopped` are written before it releases the lock, and nothing is written while it waits for the lock or for a login. So the file always names the last sync process that held TDLib, and no process replaces the record of the one that does.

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
- **THEN** the sync process does not seem to run once the heartbeat is more than 60 seconds old, or has a value no sync process writes

##### Example: the age of a heartbeat

| Heartbeat at | Now | Age | Seems to run |
| --- | --- | --- | --- |
| 1000 | 1000 | 0 | yes |
| 1000 | 1060 | 60 | yes |
| 1000 | 1061 | 61 | no |
| 1000 | 990 | 0 | yes |
| 1000 | 940 | 0 | yes |
| 1000 | 939 | the largest number | no |
| the smallest 64-bit number | 1000 | the largest number | no |
| the largest 64-bit number | 1000 | the largest number | no |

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

#### Scenario: The file of the process that holds TDLib

- **WHEN** a sync process has released TDLib and another process takes the lock
- **THEN** the first one leaves the state file as the other one writes it

##### Example: another one takes the lock during the login wait

- **GIVEN** a sync process that wrote `needs_login` and then released TDLib because a login is needed
- **WHEN** a sync process with PID 5151 takes the lock and writes its state, and the first one goes on for 325 seconds and is then ended
- **THEN** the state file is byte for byte the one PID 5151 wrote

#### Scenario: The last record before the lock is released

- **WHEN** the sync process gives TDLib up
- **THEN** its last record has no connection state, whatever TDLib reported last

##### Example: a connection that was up

| TDLib | Last connection state TDLib reported | The last record |
| --- | --- | --- |
| logged in, and the sync process is told to end | `connectionStateReady` | `stopped`, `connection_state` null |
| asks for a phone number | `connectionStateReady` | `needs_login`, `connection_state` null |

---
### Requirement: The sync process keeps TDLib open

The sync process SHALL take the `TDLibProcessLock` before it opens TDLib, and SHALL keep TDLib open without an idle close for as long as TDLib is authorized. While it holds TDLib it SHALL write the state file at least every 10 seconds, with the status `syncing`. While another process holds TDLib it SHALL open nothing, SHALL write no state, and SHALL try again every 10 seconds.

#### Scenario: A session holds TDLib when the sync process starts

- **WHEN** the sync process starts while a session holds TDLib, and the session later releases it
- **THEN** the sync process opens nothing until then, and opens TDLib at its next try

##### Example: two tries before the lock is free

- **GIVEN** a session holds the lock while the sync process makes its first two tries
- **WHEN** the sync process runs, and the lock is free at the third try
- **THEN** TDLib is opened once, at the third try, 20 seconds after the first, and the state file is written for the first time then, with the status `syncing`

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

---
### Requirement: The sync process releases TDLib while a login is needed

When TDLib is open and its authorization is anything but ready, once TDLib has had up to 60 seconds to get past the states in which it asks for its parameters or closes, the sync process SHALL write the status `needs_login`, close TDLib and release the lock, so that a session or a `telegram-all` command can log in. The same SHALL happen when TDLib stops being authorized later on. The sync process SHALL NOT send a phone number, a code or a 2FA password on its own, also when its environment or the Keychain has one. It SHALL open TDLib again 300 seconds after it released it. When TDLib cannot be given up, as "The sync process ends with TDLib closed" describes, it SHALL end instead of waiting for a login.

A TDLib that cannot be opened, for example because no API credentials were found, SHALL be treated the same way, with the authorization state `waitingForParameters`; the reason SHALL be written to standard error.

#### Scenario: Not logged in

- **WHEN** TDLib asks for a phone number
- **THEN** the sync process closes TDLib, then releases the lock, and tries again 300 seconds later

##### Example: a login made in the meantime

- **GIVEN** a TDLib that asks for a phone number the first time it is opened and is authorized the second time
- **WHEN** the sync process runs
- **THEN** TDLib is closed while the lock is still held, the lock is free afterwards, the state file, written before the lock was released, says `needs_login` with the authorization state `waitingForPhoneNumber` and no connection state, TDLib is opened again 300 seconds later, and the status is then `syncing`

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
- **WHEN** the client of the sync process enters `waitingForPhoneNumber` or `waitingForPassword`
- **THEN** its plan is to do nothing, while the plan of the server's client is to send the value

---
### Requirement: The sync process ends with TDLib closed

On SIGTERM or SIGINT the sync process SHALL stop waiting, close TDLib, write the status `stopped`, release the lock, and end with the exit status 0. When it does not hold TDLib, it SHALL only end, and leave the state file as it is.

TDLib cannot be given up when it does not report that it has closed within 30 seconds, or when an archive or a media download the sync process has cancelled still runs 2 seconds after TDLib closed and could go on writing files. The sync process SHALL then keep the lock, write the status `stopped`, say why on standard error, and end with the exit status 1, whether it was told to end or releases TDLib for a login. The end of the process releases the lock, and launchd starts an installed one again.

#### Scenario: Ended while TDLib is open

- **WHEN** the sync process is told to end while it holds TDLib
- **THEN** TDLib closes first, then the state file says `stopped`, and then the lock is released

##### Example: a clean end and a close that hangs

| When it is told to end | TDLib closes | State file | Exit status |
| --- | --- | --- | --- |
| holding TDLib | yes | `stopped`, no connection state | 0 |
| holding TDLib | not within 30 s | `stopped` | 1 |
| waiting for the lock | not open | not written | 0 |

#### Scenario: Signals

- **WHEN** a running sync process receives SIGTERM or SIGINT
- **THEN** it ends as above instead of being terminated by the signal

##### Example: each signal ends the wait

- **GIVEN** an operation that waits until it is cancelled
- **WHEN** the process sends itself SIGTERM, and in a second run SIGINT
- **THEN** the operation is cancelled each time and the process goes on

#### Scenario: TDLib cannot be given up

- **WHEN** the sync process has to release TDLib, and TDLib does not close or an archive or a media download does not end
- **THEN** it keeps the lock and ends with an error

##### Example: a close that hangs while a login is needed

- **GIVEN** a TDLib that asks for a phone number and never reports that it has closed
- **WHEN** the sync process releases it
- **THEN** the sync process ends with an error without the wait of 300 seconds, TDLib was opened once, the state file says `stopped`, and the lock is still held until the process is gone

##### Example: a request that does not end when it is cancelled

- **GIVEN** a running archive that goes on although it is cancelled
- **WHEN** the sync process is told to end, and in a second run TDLib asks for a phone number
- **THEN** each time the sync process ends with an error 2 seconds after TDLib closed, the client's connection has ended without an answer, the lock is still held, and standard error says that the archive did not end

---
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

---
### Requirement: Messages name the sync process as the holder

A message of the server or of `telegram-all` that says TDLib is in use SHALL say so when the holder is the sync process, and SHALL say that the sync process keeps TDLib until it is ended, instead of advising to wait for it. It SHALL name both ways to end it: `telegram-all sync uninstall` for an installed one, which launchd would start again after a signal, and a signal for one that was started by hand.

#### Scenario: A command while the sync process holds TDLib

- **WHEN** a `telegram-all` command, or a tool the sync process does not run, is used while the sync process holds TDLib
- **THEN** the message names the sync process and its PID and says how to end it

##### Example: the two messages

- **GIVEN** a sync process with PID 4242 that holds TDLib and has no socket
- **WHEN** `send_message` is called, and a `telegram-all` command is run
- **THEN** both messages contain `the sync process (PID 4242)`, `telegram-all sync uninstall` and `telegram-all sync run`, and neither contains `idle timeout`

---
### Requirement: Requests are handed to the sync process

While the sync process holds an authorized TDLib, it SHALL serve the Unix domain socket `relay.sock` in the directory `che-telegram-all-mcp.sync` next to the state file. The directory SHALL belong to the user, have the permissions 0700 and no access list entries, and not be reached through a symbolic link of that name; the socket SHALL have the permissions 0600 before it accepts a connection. A path longer than the 103 bytes a Unix domain socket address can hold SHALL NOT be cut short, and SHALL be refused before anything is made. What is at the place of the socket SHALL be removed only when it is a socket. When the socket cannot be made, the sync process SHALL say why on standard error, go on without it, and try again at each heartbeat.

For each connection the sync process SHALL ask the operating system for the user ID of the peer, and SHALL close the connection without reading from it when that is not its own. A connection carries one request and one answer, each one line of JSON. The socket SHALL accept exactly three kinds of request, all with typed fields: `archive`, with the parameters of `archive_chat_to_markdown`; `media`, with those of `download_message_media`; and `call`, with exactly one call and its parameters. The calls are a closed list, and nothing is added to it by similarity: `send_message`, `send_document`, `send_photo`, `edit_message`, `delete_messages`, `forward_messages`, `pin_message`, `unpin_message`, `set_chat_title`, `set_chat_description`, `mark_as_read`, `create_group`, `add_chat_member`, `get_me`, `get_user`, `get_contacts`, `get_chat` and `get_chat_members`. Anything else SHALL be refused and SHALL have no effect; no request logs in or out. A single call that is not in the list SHALL be refused with the same words as an unknown kind of request, because a later version can have added it. A field the sync process does not know, in a known request or call, SHALL be ignored.

A request SHALL have at most 1,048,576 bytes, the newline included. The server SHALL NOT send a longer one, and SHALL say its length, the limit, and that nothing was done.

Before it runs a request, the sync process SHALL check it again under the rules the tools have for their parameters, including where `output_dir` may be and which files may be sent, and SHALL answer a violation with the message the tool gives. When a request starts, which can be long after it arrived, the sync process SHALL ask once more where its `output_dir` leads. It SHALL run a request with its own TDLib, under the rules of the capability that defines the tool, and SHALL answer with the tool's own result or error. A request SHALL NOT be cut off because it takes long, and heartbeats SHALL go on while it runs.

Archives and media downloads SHALL be run one after the other. When the client of one goes away, it SHALL still run to its end, and only the answer is dropped. A call SHALL be started when it arrives, and SHALL wait neither for an archive or a media download nor for another call. When the client of a call goes away before the answer, the call SHALL be cancelled, as the server cancels a call of its own: `send_message` and `forward_messages` then wait no longer for the send result, and a call that sends files makes no further request, but goes on until the uploads under way have a result or its `timeout_seconds` has passed, as the `telegram-file-sending` capability defines; when the client has gone before the call starts, the call SHALL NOT be started. Input after the request SHALL NOT cancel it.

As soon as the sync process sees that TDLib is no longer authorized, also while TDLib is still closing, and before it closes TDLib for whatever reason, it SHALL accept no new request and SHALL refuse those that have not started. Before it closes TDLib it SHALL give the requests that run up to 5 seconds together to end. For those that run longer it SHALL first end the connections to their clients, so that no answer can follow, and then cancel them. It SHALL NOT release the lock before an archive or a media download has ended; its day files are complete ones, because each is replaced in one step. A call that has not ended SHALL NOT keep the lock once TDLib is closed, because it writes no files and can do nothing without TDLib. When TDLib is authorized again without having been closed, the sync process SHALL serve the socket again at the next heartbeat at which no request from before still runs.

#### Scenario: A request of another kind

- **WHEN** the socket receives something other than the three kinds of request
- **THEN** it answers with a refusal and nothing is run

##### Example: what the socket accepts

| Request | Answer |
| --- | --- |
| archive, chat 777, output directory, bookmark 9000 | the manifest |
| media, chat 777, message 5, output directory | the media result |
| a request of the kind `send_message` | a refusal that says the kind is unknown |
| an archive request without a chat | a refusal that says the request cannot be read |
| not JSON | a refusal that says the request cannot be read |

#### Scenario: Parameters checked again

- **WHEN** a request that did not come from the server breaks a rule for the parameters
- **THEN** the sync process answers with the tool's message and writes nothing

##### Example: parameters the sync process refuses itself

| Request | The error names |
| --- | --- |
| archive with the relative output directory `out` | `output_dir must be an absolute path` |
| media with an output directory inside `.claude` | `.claude directory` |
| archive with a link to a `.claude` directory as the chat's directory | `.claude directory` |
| archive with the bookmark -1 | `after_message_id` |
| archive with the offset `+8` | `utc_offset` |
| archive with the media limit -1 | `max_media_bytes` |
| archive with the message id 0 to retry | `retry_media_message_ids` |
| media with the message id 0 | `message_id` |

#### Scenario: A peer with another user ID

- **WHEN** a process of another user connects
- **THEN** the connection is closed and no request is read

##### Example: only the owner

- **GIVEN** a peer check that reports user ID 502 while the sync process runs as 501
- **WHEN** the peer sends an archive request
- **THEN** it gets no answer and no archive runs

#### Scenario: The place of the socket

- **WHEN** the sync process serves its socket
- **THEN** only the user can reach it

##### Example: permissions, links and long paths

| What is there | Result |
| --- | --- |
| nothing | the directory with 0700, the socket with 0600 |
| a directory with 0755 and the socket of a process that crashed | the same, and the new socket answers |
| a symbolic link with the directory's name | no socket, the reason on standard error |
| a cache directory whose path makes the socket's longer than 103 bytes | no socket and no directory, the reason on standard error |

#### Scenario: A long archive

- **WHEN** an archive request runs longer than several heartbeats
- **THEN** its answer arrives when it is done, and the state file's heartbeat went on meanwhile

##### Example: an archive of 90 seconds

- **GIVEN** an archive that takes 90 seconds of the injected clock
- **WHEN** the server hands it over
- **THEN** the server returns the manifest, and the state file was written at least 9 times in between

#### Scenario: Two requests and a client that goes away

- **WHEN** a second archive or media download arrives while one runs, or the client of one closes its connection before the answer
- **THEN** no two of them run at the same time, and none is stopped halfway

##### Example: the first client leaves

- **GIVEN** a running archive of chat 777 and a waiting archive of chat 888
- **WHEN** the first client closes its connection and the first archive then ends
- **THEN** the first archive has run to its end, the second starts only after that, and its client gets its manifest

#### Scenario: The sync process ends while it archives

- **WHEN** the sync process is told to end while one request runs and another waits
- **THEN** the waiting one is refused, and TDLib is closed once the running one has ended or 5 seconds have passed

##### Example: an archive that ends in time and one that does not

| The running archive | TDLib is closed | The running one's client gets | The waiting one's client gets |
| --- | --- | --- | --- |
| ends 2 seconds later | after it has ended | the manifest | a refusal |
| goes on until it is cancelled | 5 seconds later | the end of the connection, without an answer | a refusal |

#### Scenario: Something else at the place of the socket

- **WHEN** there is something at the place of the socket that is not a socket
- **THEN** it stays there

##### Example: a file named like the socket

| When the file appears | Result |
| --- | --- |
| before the sync process makes its socket | no socket, `is not a socket` on standard error, the file is unchanged |
| in place of the socket while it is served | the file is unchanged after the sync process has stopped taking requests |

#### Scenario: Parameters checked when a request starts

- **WHEN** the directory of a waiting request changes before the request starts
- **THEN** the rules for `output_dir` hold for what is there when it starts

##### Example: a link made while the request waits

- **GIVEN** a running archive, and an archive and a media download of chat 888 that wait
- **WHEN** the directory `888` in their output directory becomes a link into a `.claude` directory, and the first archive ends
- **THEN** both get the tool's error that names the `.claude directory`, and neither is run

#### Scenario: TDLib stops being authorized while requests are there

- **WHEN** TDLib leaves the authorized state while one request runs and another waits
- **THEN** no request is taken from then on, although TDLib has not closed yet

##### Example: TDLib that closes for 3 seconds

- **GIVEN** a running archive of chat 777 and a waiting one of chat 888
- **WHEN** TDLib reports that it is closing, and 3 seconds later that it has closed
- **THEN** the socket is gone and the archive of 888 is refused as soon as the sync process sees that TDLib is closing, and the archive of 777, which ends in time, gets its manifest

#### Scenario: A request that is cancelled gets no answer

- **WHEN** the sync process cancels a request
- **THEN** the connection to its client has ended before, and the error the request ends with is not sent

##### Example: an archive that ends with an error as soon as it is cancelled

- **GIVEN** a running archive that fails at the moment it is cancelled
- **WHEN** the sync process gives it up
- **THEN** its client already sees the end of the connection without an answer while the archive is being cancelled

#### Scenario: TDLib is authorized again without having closed

- **WHEN** TDLib leaves the authorized state and is authorized again before the sync process closes it
- **THEN** the socket is there again, and never two archives run at once

##### Example: the request of before still runs

- **GIVEN** a running archive of chat 777, and TDLib that waits for its parameters for a moment and is then authorized again
- **WHEN** the archive of 777 ends some time later, and a session then asks for an archive of chat 888
- **THEN** there is no socket until the archive of 777 has ended, both archives get their manifests, and at most one runs at a time

#### Scenario: A call while an archive runs

- **WHEN** a call arrives while an archive or another call runs
- **THEN** it is started at once and answered as soon as it has ended

##### Example: two sends beside an archive

- **GIVEN** a running archive of chat 777, a waiting one of chat 888, and two `send_message` calls to the chats 1 and 2 that both run
- **WHEN** the send to chat 2 ends, then the send to chat 1, and then the archive of 777
- **THEN** each send is answered when it ends, and the archive of 888 starts only after that of 777 has ended

#### Scenario: The client of a call goes away

- **WHEN** the client of a request that runs goes away
- **THEN** a call is cancelled, and an archive or a media download goes on

##### Example: a call and an archive whose clients are cancelled

- **GIVEN** a running `send_message` to chat 1 and a running archive of chat 777
- **WHEN** both clients are cancelled
- **THEN** both clients stop waiting, the send is cancelled, and the archive runs to its end

#### Scenario: A call that is not taken

- **WHEN** a request of the kind `call` does not have exactly one call of the list with its parameters, or breaks a rule for them
- **THEN** it is refused, or answered with the tool's message, and nothing is run

##### Example: what the socket refuses

| Request | Answer |
| --- | --- |
| `call` with `log_out`, or with `future_call` | a refusal that says the kind is unknown |
| `call` without a call, or with an empty one | a refusal that says the request cannot be read |
| `call` with both `get_me` and `get_chat`, or with both `get_me` and `future_call` | the same |
| `call` with `send_message` without a text | the same |
| `call` with `send_document` without `protected_directories` | the same |
| the kind `calls` | a refusal that says the kind is unknown |
| `call` with `mark_as_read` and no message ids | the error `message_ids is required` |

#### Scenario: A field the sync process does not know

- **WHEN** a known request has a field the sync process does not know
- **THEN** the request is run as if the field were not there

##### Example: one in the request and one in the call

- **GIVEN** a request of the kind `call` with the field `later`, and in it `send_message` to chat 5 with another field `later`
- **WHEN** the socket receives it
- **THEN** the message to chat 5 is sent

#### Scenario: A request over the size limit

- **WHEN** a request is longer than the limit
- **THEN** the server does not send it and says why

##### Example: a text of 1,048,576 bytes

- **GIVEN** a `send_message` whose text alone has 1,048,576 bytes
- **WHEN** the server hands it over
- **THEN** nothing is run, and the reason names `1048576 bytes` and says that nothing was done

#### Scenario: The sync process ends while a call runs

- **WHEN** the sync process is told to end while a call runs
- **THEN** TDLib is closed once the call has ended or 5 seconds have passed, and the lock is released

##### Example: a send that ends in time and one that does not end

| The running send | TDLib is closed | Its client gets | The lock |
| --- | --- | --- | --- |
| ends 2 seconds later | after it has ended | the result | released |
| does not end, also when it is cancelled | 5 seconds later | the end of the connection, without an answer | released as soon as TDLib has closed |

---
### Requirement: The sync process runs as a launchd user agent

`telegram-all sync install` SHALL write a launchd user agent that runs `telegram-all sync run` at login and starts it again when it ends, and SHALL load it. The agent's property list SHALL name the `telegram-all` executable by its absolute path, SHALL give the process at least 40 seconds to end, SHALL send its standard error to a log file, because launchd drops it otherwise, and SHALL contain no credential and no environment variable.

`telegram-all sync install` SHALL say which file it writes, what that file runs and that it loads it, before it does any of this. When an agent of its own is already loaded, it SHALL unload that one and wait until it has ended before it writes and loads the new one. When the agent cannot be loaded, because launchd refuses it or `launchctl` cannot be run, the command SHALL fail with the reason. It SHALL then remove the property list when there was none before, and otherwise put the earlier one back and try to load that one, and SHALL say which of these happened.

`telegram-all sync uninstall` SHALL say what it does, unload the agent, wait until it has ended, and only then remove its property list. It SHALL remove no other file, and SHALL leave the TDLib database and the login unchanged. When the agent does not end, it SHALL keep the property list and fail.

Neither command SHALL touch a file at the place of the property list that is not exactly the property list `telegram-all sync install` makes for the executable the file names: another, an additional or a missing key or value makes it somebody else's, and so does an executable that is not named by an absolute path. The commands SHALL look at it again right before they overwrite or remove it, because the agent can take a while to end.

Both commands SHALL take the agent for loaded when `launchctl print` exits with 0, and for not loaded when it exits with 113, which means that launchd does not have the service. With any other status they SHALL fail with it and change nothing more.

`telegram-all sync status` SHALL say whether the agent is installed, whether launchd has it loaded, what the state file says, and which process holds TDLib. The state file does not say that the sync process waits, so the command SHALL say that it waits for another process when launchd has the agent loaded and a process the state file does not name holds TDLib. A record whose process does not hold TDLib SHALL be reported as the last recorded state. A `needs_login` record SHALL count as current for up to 360 seconds, because the sync process writes the next one when it opens TDLib again; the command SHALL say that the sync process tries again only when that process holds TDLib or launchd has the agent loaded. When the property list is somebody else's, the command SHALL say so and also whether launchd has the job loaded. The command SHALL open no database and SHALL change nothing.

#### Scenario: Property list

- **WHEN** the property list is made
- **THEN** it runs the given executable with `sync run` and contains no secret

##### Example: the property list of an installed command

- **GIVEN** the executable `/opt/bin/telegram-all`, and an environment that has `TELEGRAM_API_HASH` set to `env-hash`
- **WHEN** the property list is made
- **THEN** its program arguments are `/opt/bin/telegram-all`, `sync`, `run`, it has no environment variables, its exit timeout is 40, and `env-hash` does not occur in it

#### Scenario: Install

- **WHEN** the user runs `telegram-all sync install` with a complete login
- **THEN** the command says what it is about to do, writes the property list and loads it

##### Example: what install does

| Before | Steps, in this order |
| --- | --- |
| no agent | says the file and what it runs; writes the file; loads it |
| an agent of an earlier install, loaded, that ends 3 seconds after it is told to | says so; unloads it; waits until launchd no longer has it; writes the file; loads it |
| an agent of an earlier install that never ends | says so; unloads it; fails; the earlier file is unchanged |
| no agent, and launchd refuses to load it with `Bootstrap failed: 5` | says so; writes the file; removes it again; fails with `Bootstrap failed: 5` |

#### Scenario: Uninstall

- **WHEN** the user runs `telegram-all sync uninstall`
- **THEN** the agent is unloaded and its property list is removed, and nothing else

##### Example: what uninstall does

| Before | After |
| --- | --- |
| an installed and loaded agent | unloaded, then the file is removed; the other files of the directory are there |
| a loaded agent whose file is gone | unloaded |
| nothing installed | it says that nothing is installed, and succeeds |
| a loaded agent that never ends | it fails, and the file is there |
| a file of that name that runs another program | it fails, and the file and launchd are not touched |

#### Scenario: Status

- **WHEN** the user runs `telegram-all sync status`
- **THEN** the output says whether the agent is installed, the status, and how old the heartbeat is

##### Example: what status says

| Agent | State file | Output says |
| --- | --- | --- |
| not installed | missing | not installed, no state file |
| installed, loaded | `syncing`, PID 4242, heartbeat 3 s ago, `connectionStateReady`; 4242 holds TDLib | installed, loaded, syncing, 3 s, connectionStateReady, and that the sync process (PID 4242) holds TDLib |
| installed, not loaded | `needs_login` | installed, not loaded, last recorded state: a login is needed, and how to log in |
| installed, loaded | `syncing`, heartbeat 400 s ago | installed, does not seem to run, 400 s |

#### Scenario: An install that fails

- **WHEN** the agent cannot be loaded
- **THEN** what was there before the install is there again, and the message says so

##### Example: what is there afterwards

| Before | Loading the new agent | Loading the earlier one | The file afterwards | The message says |
| --- | --- | --- | --- | --- |
| no agent | `launchctl` cannot be run | — | none | nothing is installed |
| an earlier agent, not loaded | `launchctl` cannot be run | cannot be run either | the earlier one | put back, not loaded |
| an earlier agent, loaded | `Bootstrap failed: 5` | works | the earlier one | `Bootstrap failed: 5`, put back and loaded again |
| an earlier agent, loaded | `Bootstrap failed: 5` | fails too | the earlier one | `Bootstrap failed: 5`, put back, not loaded |
| an earlier agent, loaded | `Bootstrap failed: 5`, and somebody has changed the file meanwhile | not tried | the changed one | changed meanwhile |

#### Scenario: A property list that is not the agent's

- **WHEN** the file at the place of the property list is not exactly what `telegram-all sync install` makes
- **THEN** it is somebody else's and stays as it is

##### Example: one that was changed

| The file | Belongs to the agent |
| --- | --- |
| what install writes, in another property list format | yes |
| with `EnvironmentVariables` added | no |
| with `KeepAlive` false, or without it | no |
| with another `StandardErrorPath` | no |
| with a fourth program argument, or without program arguments | no |
| with another label | no |
| with the executable `bin/telegram-all`, which is no absolute path | no |

##### Example: one that appears while the agent ends

- **GIVEN** an installed and loaded agent that ends 2 seconds after it is told to, and somebody who replaces its property list meanwhile
- **WHEN** `telegram-all sync install` runs, and in a second run `telegram-all sync uninstall`
- **THEN** each command fails and says that the agent has been unloaded, the replaced file is unchanged, and nothing is loaded

#### Scenario: launchd gives no clear answer

- **WHEN** `launchctl print` exits with a status that is neither 0 nor 113
- **THEN** install and uninstall fail with that status, and status says that it is unknown whether the agent is loaded

##### Example: a status that is neither 0 nor 113

- **GIVEN** a `launchctl print` that exits with 5 and says `Input/output error`
- **WHEN** install runs without a property list, and uninstall with one
- **THEN** both fail and name the status 5, no property list is written or removed, nothing is loaded or unloaded, and `telegram-all sync status` says `agent: unknown`

#### Scenario: Status while the sync process waits

- **WHEN** the user runs `telegram-all sync status` while the sync process does not hold TDLib
- **THEN** the output says what the lock and launchd tell, not only what the state file says

##### Example: who holds TDLib and whether launchd runs the agent

| Agent loaded | TDLib held by | State file | Output says |
| --- | --- | --- | --- |
| yes | 5151 | none; or `syncing`, `needs_login` or `stopped` of PID 4242 | waiting until process 5151 has released TDLib |
| yes | nobody | `needs_login`, 299 s ago | a login is needed |
| yes | nobody | `needs_login`, 361 s ago | does not seem to run |
| no | 5151 | `stopped` of PID 4242 | last recorded state: stopped, and not that it waits |

#### Scenario: A record of a process that does not hold TDLib

- **WHEN** the user runs `telegram-all sync status` and the PID in the state file does not hold TDLib
- **THEN** the output calls it the last recorded state, and promises another attempt only when the agent is loaded

##### Example: what is said of it

The state file is 3 seconds old and names PID 4242.

| Status | TDLib held by | Agent loaded | Output says |
| --- | --- | --- | --- |
| `syncing` | nobody | no | last recorded state: syncing |
| `syncing` | 5151 | no | last recorded state: syncing, and that 5151 holds TDLib |
| `needs_login` | nobody | no | last recorded state: a login is needed, how to log in, and nothing about another attempt |
| `needs_login` | nobody | yes | last recorded state: a login is needed, and that it tries again |
| `stopped` | nobody | no | last recorded state: stopped |
| `syncing` | 4242 | no | syncing, and not that it is the last recorded state |

#### Scenario: Status with a property list that is not the agent's

- **WHEN** the property list is somebody else's
- **THEN** the output says so, and says what launchd answers about the job as well

##### Example: whether launchd has the job

| `launchctl print` exits with | Output says |
| --- | --- |
| 113 | that install did not write the file |
| 0 | that install did not write the file, and that launchd has the job loaded |
| 5 | that install did not write the file, and the status 5 |

---
### Requirement: The agent is installed only when it can work

`telegram-all sync install` SHALL refuse, SHALL say why, and SHALL write no property list and leave launchd as it is, when:

- the path of its own executable, or the one it leads to through symbolic links, lies in a directory a build makes (`.build`, `DerivedData`) or in a directory for temporary files (`/tmp`, `/var/tmp`, `/var/folders`, each also under `/private`), because the file can disappear from there, or
- the login is not complete.

The login is complete when the API credentials are in the Keychain, which is where a process that launchd starts finds them, and TDLib is authorized. The command SHALL learn the latter from the state file while the sync process holds TDLib, and otherwise SHALL open TDLib itself, under the TDLib lock, without sending a phone number, a code or a password, and SHALL close it before it goes on, also when the check fails. TDLib SHALL have 30 seconds in all to take its parameters and say whether it is logged in. When another process holds TDLib, the command SHALL refuse and name it, because it cannot tell.

#### Scenario: Install refuses

- **WHEN** the user runs `telegram-all sync install` and the agent could not work
- **THEN** the command fails with the reason, and no agent is written or loaded

##### Example: when install refuses

| Executable | Login | Result |
| --- | --- | --- |
| `/work/.build/release/telegram-all` | not looked at | refused: a build directory |
| `/work/DerivedData/x/telegram-all` | not looked at | refused: a build directory |
| `/work/bin/telegram-all`, a link into `/work/.build` | not looked at | refused: a build directory |
| `/private/tmp/telegram-all` | not looked at | refused: a directory for temporary files |
| `/var/tmp/telegram-all` | not looked at | refused: a directory for temporary files |
| `/private/var/tmp/telegram-all` | not looked at | refused: a directory for temporary files |
| `/opt/bin/telegram-all` | not complete | refused with the reason of the login check |
| `/opt/bin/telegram-all` | complete | installed |

#### Scenario: The login check

- **WHEN** the login is checked
- **THEN** TDLib is opened only when that is needed to tell, and nothing is sent that logs in

##### Example: what the login check says

| Keychain | TDLib | Result |
| --- | --- | --- |
| no `TELEGRAM_API_ID` | not opened | not complete: names `TELEGRAM_API_ID` |
| both items | held by the sync process, whose state is `ready` | complete, and TDLib is not opened |
| both items | held by another process, PID 4242 | cannot tell: names 4242 |
| both items | free; authorized after the parameters | complete, and TDLib is closed |
| both items | free; asks for a phone number | not complete: says `telegram-all auth-phone`; TDLib is closed |
| both items | free; never answers | cannot tell; TDLib is closed |

#### Scenario: Parameters that get no answer

- **WHEN** TDLib does not answer its parameters, or refuses them, while the login is checked
- **THEN** the check fails within its 30 seconds, and TDLib is closed

##### Example: parameters that hang and parameters that are refused

| TDLib's answer to the parameters | Result |
| --- | --- |
| none | cannot tell: did not say within 30 seconds; TDLib is closed and the lock is free |
| the error `API_ID_INVALID` | not complete: names `API_ID_INVALID`; TDLib is closed and the lock is free |
