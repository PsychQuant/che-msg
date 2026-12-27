## ADDED Requirements

### Requirement: The sync process archives for the server

While the sync process holds TDLib, as the `telegram-sync-process` capability defines, `archive_chat_to_markdown` and `download_message_media` SHALL check their arguments in the server as always and SHALL then be run by the sync process with its TDLib, through the socket the `telegram-sync-process` capability defines. The names, the parameters, the result and the errors SHALL be those the tools have when the server uses its own TDLib: the manifest has `source: "tdlib"`, media is downloaded, and `bookmark_safe` follows the same rules.

When the sync process did not take the request, the tool SHALL do what it does while any other process holds TDLib, and SHALL say why the sync process did not run it: `archive_chat_to_markdown` archives from the local cache and says it in the source note, and `download_message_media` returns the `tdlib_in_use` error and says it in the message. These are the cases, and only these: the last heartbeat is too old for the sync process to seem to run, in which case it is not asked; the socket is missing, does not accept a connection, belongs to a process of another user, or has a path that is too long; the request could not be sent; the sync process refused it.

When the request was sent and the connection ends without an answer, the tool SHALL return `isError: true` with a JSON object whose `type` is `sync_process_unavailable`, and SHALL NOT archive from the local cache: the request can still be running or have written day files. The message SHALL say so, and that running it again is safe.

#### Scenario: Archive through the sync process

- **WHEN** `archive_chat_to_markdown` is called while the sync process holds TDLib and is synced
- **THEN** the manifest reports `source: "tdlib"` and `bookmark_safe: true`, and no TDLib client is created in the server process

##### Example: one archive and one download handed over

| Call | Sync process | Result |
| --- | --- | --- |
| archive of chat 777 after 9000 | runs, 2 new messages | the manifest, `source: "tdlib"`, `new_messages: 2`, `bookmark_safe: true` |
| media of message 5 in chat 777 | runs | the result with `path` and `size` |
| archive with a relative `output_dir` | is not asked | the same refusal as without a sync process |
| archive of chat 777 | reports the TDLib error 429 | the same `tdlib_error` as without a sync process |
| archive of chat 777 | takes the request and ends the connection | `sync_process_unavailable`, no day file written by the server |

#### Scenario: The sync process does not take the request

- **WHEN** one of the two tools is called while the sync process holds TDLib and does not take the request
- **THEN** the tool does what it does while another process holds TDLib, and says why

##### Example: archive and media without the sync process

| Sync process | Archive | Media | Both name |
| --- | --- | --- | --- |
| no socket | from the local cache | `tdlib_in_use` | that its socket is not there |
| a socket nobody serves | from the local cache | `tdlib_in_use` | that nothing answers at its socket |
| a heartbeat 400 seconds old | from the local cache, not asked | `tdlib_in_use`, not asked | the 400 seconds |
| refuses because it is ending | from the local cache | `tdlib_in_use` | the refusal |

## MODIFIED Requirements

### Requirement: Archive from the local cache

While another process holds TDLib and the sync process does not run the archive (see "The sync process archives for the server"), the tool SHALL read messages through the local reader, write day files under the same rules, download no media, count the media messages it archived in `media_pending_local_cache`, and return `source: "local-cache"` and `bookmark_safe: false` with `bookmark_unsafe_reason: "local-cache"`. Incoming senders SHALL be labelled `User <user_id>` because the local reader does not resolve names. Every block this call adds SHALL carry the provisional marker, because it lacks what the local reader cannot give (sender names, captions, the details of polls, stickers and locations, and those of messages of type `other`, such as a contact's name). A later call through TDLib that archives the same messages SHALL upgrade those blocks under the merge rule; such a call reaches them without a new argument because a local-cache call never advances the bookmark, and a call with an older `after_message_id` reaches blocks below a bookmark. Blocks written from the local cache by a version of the tool without the marker SHALL be kept unchanged, like any block that is not provisional. The tool's description and the README SHALL say that blocks written from the local cache are provisional until a call through TDLib replaces them. A message the local reader returns without a date SHALL NOT be written, because its day is unknown, and SHALL be counted in `undated_messages_skipped`; it is not lost, because such a run never advances the bookmark and a later TDLib run of the same range adds it.

#### Scenario: Another session holds TDLib

- **WHEN** `archive_chat_to_markdown` is called while process 4242 holds TDLib
- **THEN** day files are written from the local cache with every new block provisional, the manifest has `source: "local-cache"` and `bookmark_safe: false`, and no TDLib client is created in the server process

#### Scenario: Cache record without a date

- **WHEN** the local reader returns messages 30 and 20 for chat 777 and message 20 has no date
- **THEN** only message 30 is written, the manifest has `undated_messages_skipped: 1` and `new_messages: 1`, and `bookmark_safe` is false

#### Scenario: Audio archived from the local cache

- **WHEN** the local reader returns an audio message and its media directory does not exist
- **THEN** its block has the label `[audio](media/<message_id>/)` and the message counts in `media_pending_local_cache`

##### Example: cached audio counts as pending media

- **GIVEN** the local reader returns message 30 of chat 777 with `type` `audio`, and `777/media/30/` does not exist
- **WHEN** `archive_chat_to_markdown` is called while another process holds TDLib
- **THEN** the day file's block for message 30 has the body `[audio](media/30/)` after its provisional marker and header, and the manifest has `media_pending_local_cache: 1`

### Requirement: Single message media download tool

The server SHALL expose an MCP tool `download_message_media` with a required integer `chat_id`, a required integer `message_id` and a required absolute path `output_dir`. It SHALL save the message's media under `<output_dir>/<chat_id>/media/<message_id>/` using the media download rule and return a JSON object with `message_id`, `type`, `path` (the absolute path of the saved file) and `size`, without message text or caption. `output_dir` SHALL be refused, and the result SHALL have a `warning`, under the same conditions as for `archive_chat_to_markdown`. When the file already exists it SHALL return its path without downloading again. A message without a file this tool downloads (a file of one of the types `photo`, `video`, `document`, `audio`, `voice_note`, `video_note`, `animation` and `sticker`) SHALL produce `isError: true` and an error saying `message <message_id> is <name>, which has no media file this tool downloads`, where `<name>` is the message's `content_type` when it has one and its `type` otherwise, or `message <message_id> has no media file this tool downloads` when it has neither. The text SHALL NOT claim that the message has no file at all, because some contents of type `other` carry one (a game or a chat photo, for example). While another process holds TDLib and the sync process does not run the download (see "The sync process archives for the server") the tool SHALL return the `tdlib_in_use` error.

#### Scenario: Viewing one photo

- **WHEN** `download_message_media` is called for message 5243904 (a photo) in chat 777 with `output_dir` `/tmp/view`
- **THEN** the result has `path` `/tmp/view/777/media/5243904/photo.jpg` and that file exists

#### Scenario: Text message

- **WHEN** `download_message_media` is called for a text message
- **THEN** the result has `isError: true` and no file is written

##### Example: a text message and a shared contact

- **GIVEN** message 1, a text message, and message 2, whose `type` is `other` and `content_type` is `messageContact`
- **WHEN** `download_message_media` is called for each
- **THEN** the errors are `message 1 is text, which has no media file this tool downloads` and `message 2 is messageContact, which has no media file this tool downloads`, and nothing is downloaded

#### Scenario: Media saved inside a git work tree

- **WHEN** `download_message_media` is called with an `output_dir` inside a git work tree
- **THEN** the file is saved, and the result has a `warning` that names the work tree

##### Example: a photo saved in a project

- **GIVEN** message 5, a photo, in chat 777, and `output_dir` `project/notes` under a scratch directory
- **WHEN** `download_message_media` is called while there is no `.git`, and again after `project/.git` was made
- **THEN** the first result has no `warning`, the second has one that names `project`, and both have the same `path`

### Requirement: archive-telegram skill configuration and index

The plugin `che-telegram-mcp` SHALL provide a skill `archive-telegram`. It SHALL read `.claude/.telegram/config.yaml` in the current workspace with the fields `chats` (a list of entries with a required `chat_id` and an optional `label`), `output_dir`, an optional `since` date, and an optional `max_media_mb` passed to the tool as `max_media_bytes` (megabytes × 1048576). When the file is missing or has no `chats`, the skill SHALL stop and show a configuration template without calling any tool. `output_dir` SHALL be a workspace-relative or absolute path: when it is empty after trimming surrounding whitespace, contains a `..` path component, or starts with `~` (which the skill SHALL NOT expand), the skill SHALL stop without calling any tool and name `output_dir` and the rule. The skill SHALL keep `.claude/.telegram/state/archives/<slug>/index.json`, where `<slug>` is derived from `output_dir`, holding per chat `last_message_id`, the `utc_offset` used, `pending_media` (message ids whose media download failed), and a summary of the last run; it SHALL write the index by writing a temporary file and renaming it. For each listed chat the skill SHALL call `archive_chat_to_markdown` with `after_message_id` set to that chat's `last_message_id` when one exists and `since_date` set to `since` otherwise, with the recorded `utc_offset`, and with `retry_media_message_ids` set to that chat's `pending_media`. After the call it SHALL set `pending_media` to the call's `media_failed_ids`, so that ids the call listed in `media_gone_ids` are not retried again. The skill SHALL record a chat's `utc_offset` in the index before calling the tool for that chat, and when the tool refuses the offset naming a recorded `+HH:MM`/`-HH:MM` value, SHALL store that value and call once more with it. It SHALL derive `<slug>` without passing configuration values through a shell, SHALL single-quote every path it puts into a shell command, and SHALL stop without calling the archive tool when the index records a different `output_dir` than the configuration, or when `output_dir` lies inside a git repository (the repository of its nearest existing parent directory) that does not ignore files under it. When `auth_status` answers from the state file of the sync process, the skill SHALL go on when `state` is `ready` and `running` is true, and SHALL otherwise stop and tell the user what `next_step` says. When a call then returns a manifest with `source` `local-cache` that the user did not ask for, or the error `sync_process_unavailable`, the skill SHALL archive no further chat in that run and SHALL report the reason. When `auth_status` reports `tdlib_in_use`, the skill SHALL stop and tell the user to run it again later, unless the user explicitly asks to archive from the local cache.

#### Scenario: Missing configuration

- **WHEN** `/archive-telegram` runs in a workspace without `.claude/.telegram/config.yaml`
- **THEN** the skill shows a configuration template and calls no tool

#### Scenario: Another session holds TDLib when the skill runs

- **WHEN** `/archive-telegram` runs while another process holds TDLib and the user has not asked for a cache archive
- **THEN** the skill reports that TDLib is in use, suggests running again later, and calls no archive tool

#### Scenario: The sync process holds TDLib when the skill runs

- **WHEN** `/archive-telegram` runs while the sync process holds TDLib and is synced
- **THEN** the skill archives as it does when no other process holds TDLib, and the bookmark can advance

No executable check: the skill is a text that an agent follows; the tests of the tools it calls cover the answers.

#### Scenario: Bookmark advances only when safe

- **WHEN** a chat's call returns `bookmark_safe: false` with `newest_message_id` 9100 and the index holds `last_message_id` 9000
- **THEN** the index still holds 9000 for that chat after the run

#### Scenario: Output directory under the home shorthand

- **WHEN** the configuration has `output_dir: ~/archives/telegram`
- **THEN** the skill stops, names `output_dir`, asks for an absolute or workspace-relative path, and calls no tool

#### Scenario: Gone media leaves the pending list

- **WHEN** the index holds `pending_media` `[7100, 7300]` for a chat and the call returns `media_gone_ids` `[7100]` and `media_failed_ids` `[7300]`
- **THEN** the index holds `pending_media` `[7300]` for that chat after the run
