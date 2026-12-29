## RENAMED Requirements

- FROM: ### Requirement: Two archive requests are handed to the sync process
  TO: ### Requirement: Requests are handed to the sync process

## MODIFIED Requirements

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

For each connection the sync process SHALL ask the operating system for the user ID of the peer, and SHALL close the connection without reading from it when that is not its own. A connection carries one request and one answer, each one line of JSON. The socket SHALL accept exactly three kinds of request, all with typed fields: `archive`, with the parameters of `archive_chat_to_markdown`; `media`, with those of `download_message_media`; and `call`, with exactly one call and its parameters. The calls are a closed list, and nothing is added to it by similarity: `send_message`, `send_document`, `send_photo`, `edit_message`, `delete_messages`, `forward_messages`, `pin_message`, `unpin_message`, `set_chat_title`, `set_chat_description`, `mark_as_read`, `create_group`, `add_chat_member`, `get_me`, `get_user`, `get_contacts`, `get_chat` and `get_chat_members`. Anything else SHALL be refused and SHALL have no effect; no request logs in or out.

Before it runs a request, the sync process SHALL check it again under the rules the tools have for their parameters, including where `output_dir` may be and which files may be sent, and SHALL answer a violation with the message the tool gives. When a request starts, which can be long after it arrived, the sync process SHALL ask once more where its `output_dir` leads. It SHALL run a request with its own TDLib, under the rules of the capability that defines the tool, and SHALL answer with the tool's own result or error. A request SHALL NOT be cut off because it takes long, and heartbeats SHALL go on while it runs.

Archives and media downloads SHALL be run one after the other. When the client of one goes away, it SHALL still run to its end, and only the answer is dropped. A call SHALL be started when it arrives, and SHALL wait neither for an archive or a media download nor for another call. When the client of a call goes away before the answer, the call SHALL be cancelled, as the server cancels a call of its own; when the client has gone before the call starts, the call SHALL NOT be started. Input after the request SHALL NOT cancel it.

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
| `call` with `log_out` | a refusal that says the request cannot be read |
| `call` without a call, or with an empty one | the same |
| `call` with both `get_me` and `get_chat` | the same |
| `call` with `send_message` without a text | the same |
| the kind `calls` | a refusal that says the kind is unknown |
| `call` with `mark_as_read` and no message ids | the error `message_ids is required` |

#### Scenario: The sync process ends while a call runs

- **WHEN** the sync process is told to end while a call runs
- **THEN** TDLib is closed once the call has ended or 5 seconds have passed, and the lock is released

##### Example: a send that ends in time and one that does not end

| The running send | TDLib is closed | Its client gets | The lock |
| --- | --- | --- | --- |
| ends 2 seconds later | after it has ended | the result | released |
| does not end, also when it is cancelled | 5 seconds later | the end of the connection, without an answer | released as soon as TDLib has closed |
