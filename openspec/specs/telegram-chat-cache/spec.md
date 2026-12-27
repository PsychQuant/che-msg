# telegram-chat-cache Specification

## Purpose

Defines the global local cache that telegram-all keeps per Telegram account under `~/.che-msg/telegram/<account>/`: aliases that map a search name to a chat id, and a last-read mark per chat. It exists so that a name Telegram's own search cannot match (a GitHub handle, a nickname, a contact's old name) and "what is new since I last read" can be answered without repeating searches or re-reading whole pages, while the data stays owner-only on the local machine.

## Requirements

### Requirement: Cache lives in an owner-only directory per account outside every repository

The server SHALL keep the cache for one Telegram account in the directory `<home>/.che-msg/telegram/<user id>/`, where `<home>` is the current user's home directory and `<user id>` is the account's Telegram user id in decimal digits. The cache root SHALL be derived from the home directory and SHALL NOT be derived from the current working directory. Directories the server creates for the cache SHALL have mode 0700 and files it creates SHALL have mode 0600 from the moment they exist. Whenever the server writes to the cache and `<home>/.che-msg/.gitignore` does not exist, it SHALL create that file containing the single line `*`, so the directory stays ignored when the home directory is itself a git work tree; an existing one SHALL be left as it is. When `<home>/.che-msg/`, `<home>/.che-msg/telegram/`, the account directory, or a cache file is a symbolic link or is owned by another user, the cache SHALL be unavailable with reason `unsafe_path`; when one of them is owned by the current user with permission bits broader than 0700 (directories) or 0600 (files), the server SHALL remove the bits beyond those modes before using it. Reading the cache SHALL NOT create any directory or file. The `logout` tool SHALL NOT read, move or delete anything under `<home>/.che-msg/`.

#### Scenario: First use creates the layout owner-only

- **WHEN** a call records an alias for account 1234567 and `<home>/.che-msg/` does not exist
- **THEN** `<home>/.che-msg/`, `<home>/.che-msg/telegram/` and `<home>/.che-msg/telegram/1234567/` exist with mode 0700, `<home>/.che-msg/.gitignore` contains `*`, and every file in the account directory has mode 0600

#### Scenario: Working directory is a repository

- **WHEN** the server runs with a git work tree as its current working directory and records an alias
- **THEN** no file is created or changed inside that work tree

##### Example: the layout after one alias

- **GIVEN** an empty home directory, and a different, empty directory as the working directory
- **WHEN** an alias is recorded and a last-read mark is set for account 1234567
- **THEN** the home directory holds exactly the directories `.che-msg`, `.che-msg/telegram` and `.che-msg/telegram/1234567` with mode 0700, and the files `.che-msg/.gitignore` with the content `*` and a line break, and `.lock`, `aliases.json` and `last-read.json` in the account directory, all with mode 0600; and the working directory is still empty

#### Scenario: Symbolic link in the cache path

- **WHEN** `<home>/.che-msg/telegram/1234567` is a symbolic link and a call needs the cache of account 1234567
- **THEN** the cache is unavailable with reason `unsafe_path` and nothing is read or written through the link

##### Example: what is refused and what is narrowed

| What lies in the cache path | Reading and writing |
| --- | --- |
| `.che-msg`, `telegram`, the account directory, `aliases.json` or `.lock` is a symbolic link to one that is in order | `unsafe_path`; the target of the link is unchanged |
| the directories belong to another user | `unsafe_path` |
| the account directory has mode 0755 and `aliases.json` has 0644, both owned by the user | works; they then have 0700 and 0600 |

#### Scenario: Logout leaves the cache alone

- **WHEN** `logout` renames the TDLib database directory
- **THEN** every file under `<home>/.che-msg/` is unchanged

---
### Requirement: The cache directory is chosen by the logged-in account

The server SHALL choose the account directory from the account that answers the call. When TDLib answers, the account SHALL be the user id returned by TDLib `getMe`, requested at most once per TDLib client and kept until that client is released. When the local reader answers because another process holds TDLib, the account SHALL be the binlog key-value entry `my_id`, read from the same replay of the binlog key-value store the reader uses for `auth` and `sqlite_key`; the entry SHALL count only when its value is a decimal string of a positive integer. When the account cannot be determined (`getMe` fails, or `my_id` is missing or not a positive decimal integer), the cache SHALL be unavailable for that call with reason `account_unknown`: the server SHALL NOT read or write any cache file and SHALL NOT pick an account directory by any other rule, such as the only directory present.

#### Scenario: Local-cache mode identifies the account from the binlog

- **WHEN** another process holds TDLib, the binlog key-value store holds `my_id` = `1234567`, and `search_chats` finds exactly one chat
- **THEN** the alias is recorded under `<home>/.che-msg/telegram/1234567/`

#### Scenario: Binlog without my_id

- **WHEN** another process holds TDLib, the binlog key-value store has no `my_id` entry, and `get_chat_history` is called with `since_last_read: true`
- **THEN** no cache file is read or written, the history is returned without the last-read limit, and the cache note states reason `account_unknown`

#### Scenario: TDLib mode asks for the account once per client

- **WHEN** two calls that use the cache are answered by the same TDLib client
- **THEN** `getMe` is requested once, and both calls use the same account directory

#### Scenario: Two accounts do not share a cache

- **WHEN** an alias is recorded while account 1234567 is logged in, and later the same query finds no chat while account 7654321 is logged in
- **THEN** the alias recorded for account 1234567 is not used for account 7654321

##### Example: my_id values

| `my_id` value in the binlog | Account |
| --------------------------- | ------- |
| `1234567` | 1234567 |
| (absent) | unknown (`account_unknown`) |
| `0` | unknown (`account_unknown`) |
| `-5` | unknown (`account_unknown`) |
| `user1234567` | unknown (`account_unknown`) |

---
### Requirement: Cache writes are atomic and serialized across processes

Each cache file SHALL be a JSON object with an integer `version` field, which is 1 for the format this capability defines. Every change to a cache file SHALL write the complete new content to a temporary file in the same directory and then rename it over the file, so that a reader sees either the old or the new content and never part of one. A read-modify-write of a cache file SHALL hold an exclusive advisory lock on the file `.lock` in the account directory for its whole duration, so that changes made at the same time by several server processes are all kept. The server SHALL wait at most 2 seconds for the lock; when it is not obtained in that time, the change SHALL NOT be made and the cache SHALL be unavailable for that change with reason `busy`.

#### Scenario: Two processes record different aliases at once

- **WHEN** two server processes for account 1234567 each record a different alias at the same moment
- **THEN** after both calls return, the alias file holds both aliases

##### Example: twenty changes at once

- **GIVEN** the same account directory opened by separate stores, each with its own open lock file
- **WHEN** they record 20 different aliases and set the marks 1 to 20 for one chat, all at the same time
- **THEN** the alias file holds all 20 aliases and the mark is 20

#### Scenario: A write interrupted before the rename

- **WHEN** a server process stops after writing the temporary file and before renaming it
- **THEN** the alias file still holds its previous complete content and is read normally by the next call

##### Example: leftover temporary file

- **GIVEN** `aliases.json` maps the key `mira` to chat 777, and a leftover temporary file in the same directory maps `mira` to chat 777 and `lune` to chat 888
- **WHEN** the next `search_chats` with query `lune` finds no chat
- **THEN** no alias answers it, because only `aliases.json` is read, while the query `mira` is still answered with chat 777

#### Scenario: Lock held by another process

- **WHEN** another process holds the lock on `.lock` for longer than 2 seconds while `search_chats` is called with `remember_as`
- **THEN** the call returns its search result, the alias is not recorded, and the cache note states reason `busy`

##### Example: the lock is not released in time

- **GIVEN** a store with a wait of 0.2 seconds, and the lock on `.lock` held elsewhere
- **WHEN** an alias is recorded, and recorded again after the lock was released
- **THEN** the first attempt answers `busy` after at least 0.2 seconds and leaves no alias file, and the second succeeds

---
### Requirement: Cache failures never fail a tool call

A failure of the cache SHALL NOT change whether a tool call succeeds and SHALL NOT change the tool's own content except as the alias and last-read requirements define. The cache SHALL be unavailable for a call or a change with exactly one of these reasons, and with no other: `account_unknown`, `unsafe_path`, `unwritable` (a directory or file cannot be created, read or replaced, or a directory that would hold it cannot be written; this holds for reading too), `corrupt` (a cache file is not a JSON object of the expected shape), `unsupported_version` (a cache file's `version` is greater than 1), and `busy`. A corrupt file SHALL be read as empty; before the next change to it, the server SHALL rename it to `<file name>.corrupt-<UTC yyyyMMdd-HHmmss>` in the same directory and SHALL NOT delete it. A corrupt file that cannot be renamed, because a file of that name is already there, SHALL be left as it is and the change SHALL NOT be made. A file with an unsupported version SHALL be read as empty and SHALL NOT be modified, renamed or deleted.

#### Scenario: Corrupt alias file

- **WHEN** the alias file of account 1234567 contains text that is not JSON and `search_chats` finds exactly one chat
- **THEN** the search result is returned, the corrupt file is renamed to `aliases.json.corrupt-<timestamp>` with its content unchanged, and a new alias file holds the recorded alias

#### Scenario: Alias file from a newer version

- **WHEN** the alias file of account 1234567 has `version` 2 and `search_chats` is called with `remember_as`
- **THEN** the search result is returned, the alias file is byte-for-byte unchanged, and the cache note states reason `unsupported_version`

#### Scenario: Cache directory cannot be written

- **WHEN** the account directory cannot be written and `get_chat_history` is called with `since_last_read: true`
- **THEN** the call succeeds with the history not limited by a last-read mark, and the cache note states reason `unwritable`

##### Example: what each content of the alias file does

`mira` is looked up, then recorded for chat 777.

| Content of `aliases.json` | Looking up | Recording | Afterwards |
| --- | --- | --- | --- |
| not JSON | nothing, `corrupt` | succeeds | the old content is in `aliases.json.corrupt-<UTC time>`, and `aliases.json` holds `mira` |
| `[]` | nothing, `corrupt` | succeeds | the same |
| an object without `version` | nothing, `corrupt` | succeeds | the same |
| `version` 0 | nothing, `corrupt` | succeeds | the same |
| `version` 1 with an alias that has no `chat_id` | nothing, `corrupt` | succeeds | the same |
| `version` 2, whatever else it holds | nothing, `unsupported_version` | `unsupported_version` | the file is byte-for-byte unchanged and is the only one of its name |

##### Example: a call succeeds without the cache

- **GIVEN** a cache root that cannot be written, and a local reader that finds one chat and has three messages
- **WHEN** `search_chats` is called with `remember_as`, and `get_chat_history` with `since_last_read: true`
- **THEN** both succeed with the content they have without these parameters, and their cache notes begin with `cache: not-remembered` and `cache: last-read` and state `unwritable`

---
### Requirement: Aliases are recorded only from a single live search result

An alias SHALL map an alias key to a chat id. The alias key of a text SHALL be that text with every whitespace character removed and then folded for case and character width without regard to locale. The search that `search_chats` performs against TDLib or the local reader is the live search. It finds a single chat when it returns exactly one chat, `limit` is greater than 1, the search is not reported as incomplete, and the query's alias key is not empty: with `limit` 1 or an incomplete search other chats may have matched, and a blank query lists chats instead of looking for one. When the live search finds a single chat, the server SHALL record the query as an alias of that chat. `search_chats` SHALL accept an optional string parameter `remember_as`; when the live search finds a single chat, the server SHALL also record `remember_as` as an alias of that chat. When the live search does not find a single chat, the server SHALL NOT record any alias and SHALL NOT change any recorded alias. A result answered from an alias SHALL NOT cause any alias to be recorded. Recording an alias whose key is already recorded for a different chat id or title SHALL replace that entry; when the chat id and title are the same, the entry SHALL be left unchanged, so its recorded time stays the time of the first recording. Each alias SHALL store the chat id, the chat's title as the live result gave it (absent when the result had none), the text as given, and the UTC time it was recorded. A `remember_as` value whose alias key is empty or that is longer than 128 Unicode code points SHALL be rejected as an argument error before any search runs.

#### Scenario: Single result is recorded

- **WHEN** `search_chats` is called with query `Mira` and the live search returns only chat 777, titled "Mira Lune"
- **THEN** the alias key `mira` maps to chat 777 with the recorded title "Mira Lune"

#### Scenario: People with the same name are never recorded

- **WHEN** `search_chats` is called with query `Mira` and the live search returns chats 777 and 888
- **THEN** no alias is recorded and an alias `mira` recorded earlier still maps to the chat it mapped to before

#### Scenario: A handle is recorded through remember_as

- **WHEN** `search_chats` is called with query `Mira` and `remember_as` `mira-codes`, and the live search returns only chat 777
- **THEN** both alias keys `mira` and `mira-codes` map to chat 777, and the cache note's first line is `cache: remembered`

#### Scenario: remember_as with no single result

- **WHEN** `search_chats` is called with query `Lune` and `remember_as` `mira-codes`, and the live search returns two chats
- **THEN** no alias is recorded, and the cache note's first line is `cache: not-remembered` and states that the search found 2 chats

##### Example: what one search records

Each row starts from an alias `mira` for chat 555, recorded earlier. `remember_as` is `mira-codes`.

| Query | `limit` | Live search | Aliases afterwards | Note |
| --- | --- | --- | --- | --- |
| `Mira` | 20 | chat 777, "Mira Lune" | `mira` and `mira-codes` for 777 | `cache: remembered` |
| `Mira` | 20 | chats 777 and 888 | `mira` for 555 | `cache: not-remembered`, "found 2 chats" |
| `Lune` | 20 | none | `mira` for 555 | `cache: not-remembered`, "found no chat" |
| `Mira` | 1 | chat 777 | `mira` for 555 | `cache: not-remembered`, names `limit` 1 |
| `Mira` | 20 | chat 777, incomplete | `mira` for 555 | `cache: not-remembered`, "incomplete" |
| `   ` | 20 | chat 777 | `mira` for 555 | `cache: not-remembered`, "blank" |

##### Example: alias keys

| Text | Alias key | Notes |
| ---- | --------- | ----- |
| `Mira Lune` | `miralune` | space removed, case folded |
| ` MIRA  lune ` | `miralune` | every whitespace character removed |
| `ＭｉｒａＬｕｎｅ` | `miralune` | full-width letters folded |
| `mira-codes` | `mira-codes` | punctuation kept |
| `Lune Mira` | `lunemira` | word order is kept, so this is a different key |
| `   ` | (empty) | never recorded; rejected as `remember_as` |

#### Scenario: remember_as that cannot be a name

- **WHEN** `search_chats` is called with a `remember_as` that is blank, longer than 128 code points or not a string
- **THEN** the call fails with an argument error that names `remember_as`, and no search runs

---
### Requirement: Aliases answer only searches that find nothing

When the live search of `search_chats` returns no chat, the server SHALL look up the query's alias key. When an alias is found, the server SHALL read that chat by its id (TDLib `getChat` when TDLib answers; the chat's record in the local cache when the local reader answers) and SHALL return a JSON array holding that one chat object with the same fields as a search result, including the chat's current title. The result SHALL carry the cache note with the fact `alias`, stating the alias text as recorded, the chat id, the recorded time, the recorded title, and whether the current title differs from the recorded title (`yes`, `no`, or `unknown` when either title is absent). When the chat cannot be read, the server SHALL return an empty JSON array and the cache note SHALL state the alias, the chat id and that the chat could not be read; the alias SHALL NOT be removed. When the live search returns one or more chats, the server SHALL NOT look up aliases and SHALL return the live result unchanged.

#### Scenario: A renamed contact is found through the old name

- **WHEN** the alias key `mira` was recorded for chat 777 with title "Mira Lune", the chat is now titled "M. Lune", and `search_chats` with query `Mira` finds no chat
- **THEN** the result is a JSON array with chat 777 titled "M. Lune", and the cache note's first line is `cache: alias` and states the recorded title "Mira Lune" and that the title changed

##### Example: an alias answers

- **GIVEN** the alias `Mira` for chat 777, recorded with the title "Mira Lune" at 2026-10-20T03:00:00Z, and a live search that finds nothing
- **WHEN** `search_chats` is called with query `Mira`
- **THEN** the answer and the note are, by what reading chat 777 gives:

| Chat 777 now | Chats in the answer | The note's lines after `cache: alias` contain |
| --- | --- | --- |
| "M. Lune" | 777 "M. Lune" | `alias "Mira" -> chat 777, recorded 2026-10-20T03:00:00Z`, `recorded title: Mira Lune`, `title changed: yes` |
| "Mira Lune" | 777 "Mira Lune" | the same with `title changed: no` |
| no title | 777 without a title | the same with `title changed: unknown` |
| cannot be read | none | `alias "Mira" -> chat 777, recorded 2026-10-20T03:00:00Z`, `chat 777 could not be read` |

#### Scenario: A handle Telegram cannot match

- **WHEN** the alias key `mira-codes` was recorded for chat 777 and `search_chats` with query `mira-codes` finds no chat
- **THEN** the result is a JSON array with chat 777, and the cache note's first line is `cache: alias`

#### Scenario: A live result takes precedence over an alias

- **WHEN** the alias key `mira` maps to chat 777 and `search_chats` with query `Mira` returns chat 999 from the live search
- **THEN** the result is the live result with chat 999 only, and it carries no cache note

---
### Requirement: since_last_read limits history to messages after the last-read mark

`get_chat_history` SHALL accept an optional boolean parameter `since_last_read`. When it is absent or false, the server SHALL NOT read or write the last-read mark and the result SHALL be what it is without this capability. When it is true and `from_message_id` is non-zero, or `since_date` or `until_date` is given, the call SHALL fail with an argument error naming the conflicting parameter. When it is true, the cap SHALL be `max_messages` when given and `limit` otherwise (default 50); the server SHALL read the newest messages of the chat as it does by default but SHALL request one message more than the cap (at most 10,000 messages, the most one call reads), so that a chat with exactly as many new messages as the cap is recognized as reaching the mark. `format` and `utc_offset` SHALL apply to the messages that are left. When the account has a last-read mark for the chat, the result SHALL contain only the messages whose `id` is greater than the mark, newest first, at most the cap, with the same message fields as without `since_last_read`. When there is no mark, or the cache is unavailable, the result SHALL contain the newest messages up to the cap, not limited. Every result of a call with `since_last_read: true` SHALL carry the cache note with the fact `last-read`, stating the mark before the call (or that there was none), how many messages were returned, and the mark after the call with whether it advanced and, when it did not, the reason; when the cache is unavailable, the note SHALL state that the limit was not applied and the reason.

#### Scenario: Only newer messages are returned

- **WHEN** chat 777 has the last-read mark 103 and `get_chat_history` is called with `chat_id` 777, `limit` 3 and `since_last_read: true`, and the newest messages are 105, 104, 103, 102
- **THEN** the result contains messages 105 and 104 only, and the cache note's first line is `cache: last-read`

##### Example: the same two messages in both formats

- **GIVEN** the mark 103 for chat 777, and the messages 105, 104, 103, 102 in the local cache, 105 a location
- **WHEN** `get_chat_history` is called with `chat_id` 777, `limit` 3 and `since_last_read: true`, with `format` absent and then `lines`
- **THEN** the first answer is an array with the objects of 105 and 104 exactly as a call without `since_last_read` gives them, the second has the lines of 105 and 104 and no other, and both notes state `last-read mark before this call: 103` and `returned 2 messages`

#### Scenario: Conflicting parameters

- **WHEN** `get_chat_history` is called with `since_last_read: true` and `since_date` `2026-10-01`
- **THEN** the call fails with an argument error that names `since_date`

##### Example: which arguments go together

| Arguments next to `chat_id` | Outcome |
| --- | --- |
| `since_last_read: true`, `from_message_id` 999 | error naming `from_message_id` |
| `since_last_read: true`, `since_date` `2026-10-01` | error naming `since_date` |
| `since_last_read: true`, `until_date` `2026-10-01` | error naming `until_date` |
| `since_last_read: "yes"` | error naming `since_last_read` |
| `since_last_read: true`, `from_message_id` 0, `limit` 3, `max_messages` 7 | accepted; the cap is 7 |
| `since_last_read: true`, `limit` 3 | accepted; the cap is 3 |
| `since_last_read: false`, `since_date` `2026-10-01` | accepted; reads as before |

#### Scenario: Default reads leave the mark alone

- **WHEN** `get_chat_history` is called without `since_last_read` for a chat whose last-read mark is 103
- **THEN** the result is the same as before this capability existed and the mark is still 103

---
### Requirement: The last-read mark advances only over messages a caller has received

After a successful `get_chat_history` call with `since_last_read: true`, the server SHALL set the chat's last-read mark to the largest message id in the result only when all of the following hold: the read reached the previous mark (a fetched message had an id at or below the mark), or reached the beginning of the chat history (fewer messages were fetched than requested), or there was no previous mark; TDLib answered the call; and TDLib was synced with Telegram at the end of the call. Otherwise the mark SHALL stay as it was and the cache note SHALL give exactly one reason, the first of these that applies: `incomplete` (more messages newer than the mark than the cap), `local-cache` (the local reader answered), `not-synced` (TDLib was not synced at the end of the call), or, when the new mark could not be stored, the reason the cache was unavailable. When the mark could not be read before the call, for any reason other than `corrupt`, the server SHALL leave it as it is: a mark may still be there, and moving it would hide messages this call left out. A corrupt file holds no mark any more, so the call counts as one without a previous mark. The mark SHALL be set only after the answer has been built, so that a call that fails leaves it as it was. The mark SHALL never decrease, including when several processes set it at once. When the result contains no message, the mark SHALL stay as it was.

#### Scenario: More new messages than the cap

- **WHEN** chat 777 has the last-read mark 101, `get_chat_history` is called with `limit` 3 and `since_last_read: true`, and messages 105, 104, 103, 102 are all newer than the mark
- **THEN** the result contains 105, 104 and 103, the mark stays 101, and the cache note states that it did not advance with reason `incomplete`

#### Scenario: The mark cannot be read

- **WHEN** chat 777 has the last-read mark 50, the account directory cannot be written while the mark is read, and can be again when the call ends
- **THEN** the result is not limited, the cache note states reason `unwritable`, and the mark is still 50

#### Scenario: Answered from the local cache

- **WHEN** another process holds TDLib and `get_chat_history` is called with `since_last_read: true` for a chat whose mark is 103
- **THEN** the result is limited to messages newer than 103, the mark stays 103, and the cache note states reason `local-cache`

##### Example: mark transitions with a cap of 3

The server requests 4 messages (the cap plus one). Message ids are simplified.

| Mark before | Fetched, newest first | Answered by | Synced at end | Result | Mark after | Reason when not advanced |
| ----------- | --------------------- | ----------- | ------------- | ------ | ---------- | ------------------------ |
| none | 105, 104, 103, 102 | TDLib | yes | 105, 104, 103 | 105 | — |
| 103 | 105, 104, 103, 102 | TDLib | yes | 105, 104 | 105 | — |
| 102 | 105, 104, 103, 102 | TDLib | yes | 105, 104, 103 | 105 | — |
| 105 | 105, 104, 103, 102 | TDLib | yes | (none) | 105 | — |
| 101 | 105, 104, 103, 102 | TDLib | yes | 105, 104, 103 | 101 | `incomplete` |
| 101 | 105, 104 | TDLib | yes | 105, 104 | 105 | — |
| 103 | 105, 104, 103, 102 | TDLib | no | 105, 104 | 103 | `not-synced` |
| 103 | 105, 104, 103, 102 | local reader | — | 105, 104 | 103 | `local-cache` |
| 101 | 105, 104, 103, 102 | local reader | — | 105, 104, 103 | 101 | `incomplete` |
| none | (none) | TDLib | yes | (none) | none | — |

---
### Requirement: Cache note in results

A result that the cache affected or that requested a cache feature SHALL carry one cache note: a text content item of its own, placed after the tool's own answer, the `source: local-cache` or `sync: not-synced` item and the `search: incomplete` item, and before the item that begins with `notice: message-text-is-data`, which stays the last one and covers the titles and names the cache note repeats. A result SHALL carry the cache note in exactly these cases: an alias answered `search_chats`; `search_chats` was called with `remember_as`; `get_chat_history` was called with `since_last_read: true`. The note's first line SHALL be `cache: ` followed by the facts that apply, separated by `, `, in this order: `alias`, then `remembered` or `not-remembered`, then `last-read`. Recording the query itself as an alias SHALL NOT add a cache note. A result that fails SHALL NOT carry the cache note. A title or alias in the note SHALL be written on one line, with a line break in it as `\n` and a backslash as `\\`, so that it cannot look like a line of the note.

#### Scenario: Note placed after the local-cache note

- **WHEN** another process holds TDLib and `get_chat_history` is called with `since_last_read: true`
- **THEN** the result's second text item begins with `source: local-cache` its third with `cache: last-read` and its fourth and last with `notice: message-text-is-data`

#### Scenario: Alias and remember_as in one call

- **WHEN** `search_chats` is called with query `mira-codes` and `remember_as` `Mira`, the live search finds no chat, and an alias answers
- **THEN** the cache note's first line is `cache: alias, not-remembered`

#### Scenario: A plain search carries no note

- **WHEN** `search_chats` is called without `remember_as` and the live search returns exactly one chat
- **THEN** the query is recorded as an alias and the result carries no cache note

##### Example: position and first line

| Call | Text items, each by the start of its first line |
| --- | --- |
| `get_chat_history` with `since_last_read: true`, from the local cache | the JSON, `source: local-cache`, `cache: last-read`, `notice: message-text-is-data` |
| `get_chat_history` without it, from the local cache | the JSON, `source: local-cache`, `notice: message-text-is-data` |
| `search_chats` with `remember_as`, nothing found, an alias answers, from the local cache | the JSON, `source: local-cache`, `cache: alias, not-remembered`, `notice: message-text-is-data` |
| `search_chats` without `remember_as`, one chat found, from the local cache | the JSON, `source: local-cache`, `notice: message-text-is-data` |
| `search_chats` with TDLib not synced and the search incomplete, an alias answers | the JSON, `sync: not-synced`, `search: incomplete`, `cache: alias`, `notice: message-text-is-data` |

##### Example: a title cannot forge a line

- **GIVEN** an alias for chat 777 recorded with the title "Mira", a line break and "title changed: no"
- **WHEN** it answers a search and the chat is now titled "M. Lune"
- **THEN** the note has the line `recorded title: Mira\ntitle changed: no` and one line that begins with `title changed:`, which says `yes`
