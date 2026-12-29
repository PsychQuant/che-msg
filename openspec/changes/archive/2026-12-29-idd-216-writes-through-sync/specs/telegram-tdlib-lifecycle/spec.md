## ADDED Requirements

### Requirement: Calls handed to the sync process

While the sync process holds TDLib, as the `telegram-sync-process` capability defines, each tool that is a call in the closed list of that capability SHALL check its arguments in the server as always, and the files of `send_document` and `send_photo` as the `telegram-file-sending` capability defines, and SHALL then be run by the sync process with its TDLib. The parameters, the result and the errors SHALL be those the tool has when the server uses its own TDLib, apart from the two errors below. The server SHALL ask for a call once: it SHALL NOT repeat it, and SHALL NOT open TDLib for it.

When the sync process did not take the call, in the cases the `telegram-chat-archive` capability lists for an archive and only in these, the tool SHALL return the error it returns while any other process holds TDLib, and the message SHALL say why the sync process did not run it. When the reason is that the sync process does not know the kind of the request, the message SHALL say that it is older than the server, and to update `telegram-all` and run `telegram-all sync install` again.

When the call was sent and the connection ends without an answer, the tool SHALL return `isError: true` with a JSON object whose `type` is `sync_process_unavailable`. For a call that changes something, the message SHALL say that it may have been done, in whole or in part, or may still be done later, and to check the chat before repeating it, and SHALL NOT say that repeating is safe. The calls that change nothing are `get_me`, `get_user`, `get_contacts`, `get_chat` and `get_chat_members`, and only these; their message SHALL say that they can be repeated.

Two errors of TDLib name a next step that only helps with a TDLib of the server's own, so they SHALL have another one when the sync process answers: an unknown chat SHALL keep its code and message, and its hint SHALL say that `get_chats` does not load the chat while the sync process holds TDLib, and how to end that process; a TDLib that is closed or not logged in SHALL be answered with an error that says the request was not sent and names `auth_status`.

#### Scenario: A tool handed to the sync process

- **WHEN** a tool that is a call is used while the sync process holds TDLib
- **THEN** its answer is the one it has when the server uses its own TDLib, and no TDLib client is created in the server process

##### Example: each tool with its answers and errors

| TDLib of the sync process | Result, for each of the 18 tools |
| --- | --- |
| answers | the same result as without a sync process, asked for once |
| the TDLib error 429 `Too Many Requests: retry after 9` | the same `tdlib_error` |
| another error | the same error text |

#### Scenario: The sync process does not take a call

- **WHEN** a tool that is a call is used while the sync process holds TDLib and does not take it
- **THEN** nothing is done, and the error says why

##### Example: where it can break

| Tool | Sync process | Error | The message says |
| --- | --- | --- | --- |
| `send_message` | no socket | `tdlib_in_use` | that its socket is not there |
| `get_me` | no socket | `local_reader_unsupported` | that its socket is not there |
| `send_message` | does not know the kind | `tdlib_in_use` | to update `telegram-all` and run `telegram-all sync install` again |

#### Scenario: A call without an answer

- **WHEN** the sync process takes a call and the connection ends without an answer
- **THEN** the error says whether the call can be repeated

##### Example: a write and a read

| Call | `type` | The message says |
| --- | --- | --- |
| each of the 13 that change something | `sync_process_unavailable` | that it may have been done, and to check the chat before repeating it |
| each of the 5 that change nothing | `sync_process_unavailable` | that it changes nothing and can be repeated |

#### Scenario: A next step that fits the sync process

- **WHEN** the TDLib of the sync process reports an unknown chat, or is closed or not logged in
- **THEN** the error names a next step that works while the sync process holds TDLib

##### Example: an unknown chat and a closed TDLib

| The sync process reports | The answer to `send_message` |
| --- | --- |
| `Chat not found` with code 400 for chat 777 | the same code and message, and a hint that names how to end the sync process |
| that TDLib is closed, or that nobody is logged in | an error that names `auth_status`, and neither `/mcp` nor `auth_send_phone` |

## MODIFIED Requirements

### Requirement: Tool routing while TDLib is held by another process

While another process holds TDLib, and it is not the sync process, the server SHALL route each tool as follows: `get_chats`, `search_chats`, `get_chat_history`, `search_messages` and `dump_chat_to_markdown` SHALL be answered by the local reader; `archive_chat_to_markdown` SHALL write its day files from the local reader's messages as the `telegram-chat-archive` capability defines, reporting `source: "local-cache"` and `bookmark_safe: false`; `download_message_media` SHALL return a `tdlib_in_use` error because the local cache holds no media files; `get_me`, `get_user`, `get_contacts`, `get_chat` and `get_chat_members` SHALL return a `local_reader_unsupported` error; every other tool, including `send_message`, `auth_run` and `logout`, SHALL return a `tdlib_in_use` error. While the sync process holds TDLib, as the `telegram-sync-process` capability defines, the same routing SHALL apply with three exceptions, and only these: `auth_status` SHALL be answered from the state file, as the `telegram-auth-coordination` capability defines, `archive_chat_to_markdown` and `download_message_media` SHALL be handed to the sync process, as the `telegram-chat-archive` capability defines, which also says when they are routed as for any other holder instead, and the calls listed in the `telegram-sync-process` capability SHALL be handed to it as the requirement "Calls handed to the sync process" defines. Each error SHALL be an MCP tool result with `isError: true` whose single content item is a JSON object with a `type` field.

#### Scenario: Write tool while TDLib is held elsewhere

- **WHEN** `send_message` is called while process 4242, which is not the sync process, holds TDLib
- **THEN** the result has `isError: true` and content `{"type":"tdlib_in_use","lock_holder_pid":4242,"message":...}`

#### Scenario: Unsupported read tool while TDLib is held elsewhere

- **WHEN** `get_user` is called while another process, which is not the sync process, holds TDLib
- **THEN** the result has `isError: true` and content `{"type":"local_reader_unsupported","tool":"get_user","message":...}`

#### Scenario: Supported read tool while TDLib is held elsewhere

- **WHEN** `get_chat_history` is called while another process holds TDLib
- **THEN** the local reader answers the call and no TDLib client is created in the server process

#### Scenario: Archive tool while TDLib is held elsewhere

- **WHEN** `archive_chat_to_markdown` is called while another process, which is not the sync process, holds TDLib
- **THEN** day files are written from the local reader's messages, the manifest reports `source: "local-cache"` and `bookmark_safe: false`, and no TDLib client is created in the server process

##### Example: routing table

| Tool | TDLib free | TDLib held by another process | TDLib held by the sync process |
| ---- | ---------- | -------------------- | ---- |
| `get_chats` | TDLib | local reader | local reader |
| `search_chats` | TDLib | local reader | local reader |
| `get_chat_history` | TDLib | local reader | local reader |
| `search_messages` | TDLib | local reader | local reader |
| `dump_chat_to_markdown` | TDLib | local reader | local reader |
| `archive_chat_to_markdown` | TDLib | local reader (`bookmark_safe: false`) | the sync process |
| `download_message_media` | TDLib | `tdlib_in_use` | the sync process |
| `get_me`, `get_user`, `get_contacts`, `get_chat`, `get_chat_members` | TDLib | `local_reader_unsupported` | the sync process |
| `send_message`, `send_document`, `send_photo`, `edit_message`, `delete_messages`, `forward_messages`, `pin_message`, `unpin_message`, `set_chat_title`, `set_chat_description`, `mark_as_read`, `create_group`, `add_chat_member` | TDLib | `tdlib_in_use` | the sync process |
| `auth_status` | TDLib | `tdlib_in_use` | state file |
| `auth_set_parameters`, `auth_send_phone`, `auth_send_code`, `auth_send_password`, `auth_run`, `logout` | TDLib | `tdlib_in_use` | `tdlib_in_use` |

---
### Requirement: Answers from TDLib state when TDLib is not synced

When one of the read tools — `get_chats`, `search_chats`, `get_chat_history`, `search_messages`, `dump_chat_to_markdown`, `get_me`, `get_user`, `get_contacts`, `get_chat`, `get_chat_members` — is answered by the TDLib client, authorization is `ready`, the call succeeds, and TDLib is not synced at the time of answering, the result SHALL contain a second text item after the tool's own content. The item SHALL begin with the line `sync: not-synced` and SHALL state the latest connection state, the unsynced duration in whole seconds, and that messages and changes newer than what TDLib last received can be absent from the result. When the latest connection state is `connectionStateWaitingForNetwork` or `connectionStateConnectingToProxy`, the item SHALL also state that TDLib reports no connection to Telegram and to check the network or proxy. When the session is stalled (the latest connection state is `connectionStateUpdating` and the updating duration has reached 120 seconds), the item SHALL also state that a session invalidated by Telegram is the likely cause and that the remedy, after asking the user, is `logout` followed by `auth_run`. Other tools (authentication tools, `logout`, and tools that change data) SHALL NOT carry this item. When TDLib is synced, or the call fails, the result SHALL NOT contain this item. Results from the local cache (TDLib held by another process) keep their own source note and SHALL NOT carry this item. A read tool that the sync process answered SHALL carry the item under the same conditions, with the state the state file gives after the answer; when it names `logout`, it SHALL also say that the sync process has to be ended first.

#### Scenario: Read while TDLib is updating

- **WHEN** `get_chats` is answered by the TDLib client while TDLib is in `connectionStateUpdating` with an unsynced duration of 40 seconds
- **THEN** the result's second text item begins with `sync: not-synced`, names `connectionStateUpdating`, states 40 seconds, and states that newer messages can be absent

#### Scenario: Read while synced

- **WHEN** `get_chats` is answered by the TDLib client while TDLib is in `connectionStateReady`
- **THEN** no content item of the result begins with `sync: not-synced`

#### Scenario: Long stall names the remedy and asks for the user

- **WHEN** `get_chat_history` is answered by the TDLib client while TDLib is in `connectionStateUpdating` with an updating duration of 125 seconds
- **THEN** the second text item states that a session invalidated by Telegram is the likely cause, says to ask the user first, and names `logout` followed by `auth_run`

#### Scenario: Offline is not a stall

- **WHEN** `get_chats` is answered while TDLib is in `connectionStateWaitingForNetwork` with an unsynced duration of 300 seconds
- **THEN** the second text item says to check the network and does not name `logout`

#### Scenario: Non-read tools carry no note

- **WHEN** `auth_status` or `send_message` succeeds through the TDLib client while TDLib is not synced
- **THEN** the result contains only the tool's own content

##### Example: sync note lines

| Connection state | Unsynced / updating duration | Note contains |
| --- | --- | --- |
| connectionStateReady | 0 / 0 | (no note) |
| connectionStateUpdating | 40 / 40 | `sync: not-synced`, `connectionStateUpdating`, `40 s`, newer messages can be absent |
| connectionStateUpdating | 125 / 125 | the above with `125 s`, plus likely cause: session invalidated by Telegram, ask the user, `logout` then `auth_run` |
| connectionStateWaitingForNetwork | 300 / 0 | `sync: not-synced`, `connectionStateWaitingForNetwork`, `300 s`, newer messages can be absent, check the network; no `logout` |

#### Scenario: A read handed to an unsynced sync process

- **WHEN** a call succeeds through the sync process while its TDLib is not synced
- **THEN** the result carries the item when the call is a read, and does not when it changes something

##### Example: which tools carry the note

| Call | State of the sync process | Item |
| --- | --- | --- |
| each of `get_me`, `get_user`, `get_contacts`, `get_chat`, `get_chat_members` | `connectionStateUpdating` for 40 s | `sync: not-synced`, without `logout` |
| each other call of the list | `connectionStateUpdating` for 40 s | none |
| `get_me` | `connectionStateUpdating` for 400 s | names `logout`, and that the sync process with its PID has to be ended first |
