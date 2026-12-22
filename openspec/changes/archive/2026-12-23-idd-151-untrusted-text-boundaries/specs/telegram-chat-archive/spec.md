## MODIFIED Requirements

### Requirement: Archive tool parameters

The server SHALL expose an MCP tool `archive_chat_to_markdown` with a required integer `chat_id`, a required string `output_dir`, an optional integer `after_message_id`, an optional string `since_date` in the form `YYYY-MM-DD`, an optional string `utc_offset` in the form `+HH:MM` or `-HH:MM` and at most 18:00 either way, an optional integer `max_media_bytes`, and an optional list of integers `retry_media_message_ids`. `output_dir` SHALL be an absolute path, and SHALL be refused, before any message is read and before anything is created, when any component of `<output_dir>/<chat_id>` is `.claude`, compared without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved; no other directory name is refused. When `<output_dir>/<chat_id>` is inside a git work tree, which means that it or a directory above it, symbolic links resolved, holds a directory or file named `.git`, the archive SHALL be written as usual and every result that is not an error SHALL have a `warning` naming the nearest such directory and asking to make sure that git ignores the archive; otherwise the result SHALL have no `warning`. The tool SHALL create `<output_dir>/<chat_id>/` when it does not exist. When both `after_message_id` and `since_date` are given, `after_message_id` SHALL take precedence. When `utc_offset` is absent, the offset recorded in the existing day files of `<output_dir>/<chat_id>/` SHALL be used, and the server's local offset at the time of the call only when there is no day file; `since_date` SHALL start at midnight at the offset used. A given `utc_offset` that differs from the recorded one SHALL be refused with a message naming both. Without `utc_offset`, a day file that is not a regular file, a day file without a readable offset, or day files recording different offsets (compared as offsets, so `-00:00` equals `+00:00`) SHALL be refused with a message naming the file, or two files that differ and their offsets. These refusals SHALL come before any message is read. An invalid argument SHALL produce an MCP tool result with `isError: true` and a message naming the argument, and SHALL NOT write any file. Two calls archiving the same `chat_id` into the same `output_dir` SHALL NOT run at the same time: while one runs, another SHALL fail with an error saying so and SHALL NOT write any file.

#### Scenario: Relative output directory is refused

- **WHEN** `archive_chat_to_markdown` is called with `output_dir` `archives/telegram`
- **THEN** the result has `isError: true`, the message names `output_dir`, and no file is written

#### Scenario: Concurrent archive of one chat is refused

- **WHEN** a call archives chat 777 into `/tmp/a` while another call archiving chat 777 into `/tmp/a` is still running
- **THEN** the second call returns `isError: true` saying another archive of chat 777 is running, and writes no file

#### Scenario: Bookmark takes precedence over a start date

- **WHEN** the tool is called with `after_message_id` 9000 and `since_date` `2026-01-01`
- **THEN** only messages with an id greater than 9000 are archived, regardless of their date

#### Scenario: The clock changes after the first archive

- **WHEN** a chat was archived without `utc_offset` while the server was at one offset, and the tool is called without `utc_offset` while the server is at another
- **THEN** the call succeeds at the offset the day files record

##### Example: archived in summer, called again in winter

- **GIVEN** a first call without `utc_offset` while the server is at `+02:00`, which wrote `777/2026-10-20.md`
- **WHEN** the tool is called without `utc_offset` while the server is at `+01:00`, and the chat has a new message sent at Unix 1793658600 (00:30 on 2026-11-03 at `+02:00`)
- **THEN** the message is written to `777/2026-11-03.md` with the time `00:30` and `utc_offset` `+02:00`, and `777/2026-10-20.md` is byte-identical to before

##### Example: which offset a call uses

| `utc_offset` given | Recorded in the day files | Server | Outcome |
| --- | --- | --- | --- |
| absent | `+08:00` | `+01:00` | archives at `+08:00` |
| absent | no day file | `+01:00` | archives at `+01:00` |
| `+08:00` | `+08:00` | `+01:00` | archives at `+08:00` |
| `+05:30` | no day file | `+01:00` | archives at `+05:30` |
| `+01:00` | `+08:00` | `+01:00` | refused, naming `utc_offset`, `+01:00` and `+08:00` |

##### Example: since_date starts at the recorded offset

- **GIVEN** day files at `+02:00`, the server at `+01:00`, and messages sent at Unix 1793656799 (23:59:59 on 2026-11-02 at `+02:00`) and 1793658600 (00:30 on 2026-11-03 at `+02:00`)
- **WHEN** the tool is called with `since_date` `2026-11-03` and no `utc_offset`
- **THEN** only the second message is archived, in `777/2026-11-03.md`

#### Scenario: Day files whose offset cannot be used

- **WHEN** the tool is called without `utc_offset` and the existing day files do not all record one same readable offset
- **THEN** the result has `isError: true`, names the day file, no message is read, and no day file is written

##### Example: day files refused without utc_offset

| Day files | Refused naming |
| --- | --- |
| `2026-10-20.md` without `utc_offset` | `2026-10-20.md`, no readable `utc_offset` |
| `2026-10-20.md` at `+02:00`, `2026-10-21.md` without `utc_offset` | `2026-10-21.md`, no readable `utc_offset` |
| `2026-10-20.md` at `+02:00`, `2026-10-30.md` at `+01:00` | both files and both offsets |

#### Scenario: Output directory inside a .claude directory

- **WHEN** the tool is called with an `output_dir` that is, is inside or leads into a directory named `.claude`
- **THEN** the result has `isError: true`, the message names `output_dir` and `.claude`, no message is read, and nothing is created

##### Example: which output directories are refused

Chat 777, `output_dir` under a scratch directory:

| `output_dir` | Outcome |
| --- | --- |
| `project/.claude` | refused |
| `project/.claude/rules/telegram` | refused |
| `project/.Claude/telegram` | refused |
| `link/telegram`, where `link` is a symbolic link to `project/.claude/rules` | refused |
| `chats`, where `chats/777` is a symbolic link to `project/.claude/rules` | refused |
| `project/.claude-archive/telegram` | archived |
| `project/claude/telegram` | archived |

#### Scenario: Output directory inside a git work tree

- **WHEN** the tool is called with an `output_dir` inside a git work tree
- **THEN** the day files are written, and the result has a `warning` that names the work tree

##### Example: which archives get a warning

| Under a scratch directory | `output_dir` | `warning` |
| --- | --- | --- |
| `project/.git` is a directory | `project/notes/a` | names `project` |
| `project/.git` is a file, as in a linked work tree | `project/notes/b` | names `project` |
| `project/.git` is a directory, `link` is a symbolic link to `project/notes` | `link/c` | names `project` |
| there is no `.git` | `project/notes/d` | absent |

### Requirement: Single message media download tool

The server SHALL expose an MCP tool `download_message_media` with a required integer `chat_id`, a required integer `message_id` and a required absolute path `output_dir`. It SHALL save the message's media under `<output_dir>/<chat_id>/media/<message_id>/` using the media download rule and return a JSON object with `message_id`, `type`, `path` (the absolute path of the saved file) and `size`, without message text or caption. `output_dir` SHALL be refused, and the result SHALL have a `warning`, under the same conditions as for `archive_chat_to_markdown`. When the file already exists it SHALL return its path without downloading again. A message without a file this tool downloads (a file of one of the types `photo`, `video`, `document`, `audio`, `voice_note`, `video_note`, `animation` and `sticker`) SHALL produce `isError: true` and an error saying `message <message_id> is <name>, which has no media file this tool downloads`, where `<name>` is the message's `content_type` when it has one and its `type` otherwise, or `message <message_id> has no media file this tool downloads` when it has neither. The text SHALL NOT claim that the message has no file at all, because some contents of type `other` carry one (a game or a chat photo, for example). While another process holds TDLib the tool SHALL return the `tdlib_in_use` error.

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
