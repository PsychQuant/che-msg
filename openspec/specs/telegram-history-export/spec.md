# telegram-history-export Specification

## Purpose

TBD - created by archiving change 'add-chat-history-export'. Update Purpose after archive.

## Requirements

### Requirement: Bulk chat history retrieval with bounded termination

The `TelegramAllLib.TDLibClient.getChatHistory` library method SHALL accept an optional `maxMessages: Int?` parameter. When `maxMessages` is non-nil, the method SHALL internally iterate TDLib `getChatHistory` calls from newest toward oldest, accumulating messages until any of the following termination conditions is met:

- The accumulated message count reaches `maxMessages`.
- A TDLib response returns an empty `messages` array (conversation start reached).
- The oldest message in the current batch has a `date` value strictly less than `sinceDate` (when `sinceDate` is non-nil).

The returned JSON array SHALL contain only messages that satisfy the date range filter, ordered newest first.

#### Scenario: Reach max message cap

- **WHEN** the caller invokes `getChatHistory(chatId:, maxMessages: 200)` on a chat with 1000 messages
- **THEN** the method performs repeated TDLib calls until 200 messages are accumulated
- **AND** returns a JSON array of exactly 200 messages ordered newest first

#### Scenario: Reach conversation start

- **WHEN** the caller invokes `getChatHistory(chatId:, maxMessages: 10000)` on a chat with only 42 messages total
- **THEN** the method terminates when TDLib returns an empty batch
- **AND** returns a JSON array of 42 messages

#### Scenario: Early termination by sinceDate

- **WHEN** the caller invokes `getChatHistory(chatId:, maxMessages: 10000, sinceDate: <2026-04-01>)` on a chat whose oldest included message is from 2026-04-10
- **THEN** the method stops paginating as soon as a batch contains any message with `date < 2026-04-01`
- **AND** the returned array excludes messages older than 2026-04-01


<!-- @trace
source: add-chat-history-export
updated: 2026-04-16
code:
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientDateFilterTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownSenderResolveTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownFormatTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientBackwardCompatTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MessageFilters.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientPaginationTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
-->

---
### Requirement: Client-side date range filtering independent of pagination

The `getChatHistory` library method SHALL apply `sinceDate` and `untilDate` filters on the Swift client side for every returned message regardless of whether `maxMessages` is nil or non-nil. A message MUST be included in the result if and only if `sinceDate <= message.date <= untilDate` (where unspecified bounds are treated as open).

Single-page retrieval combined with date filtering is a valid invocation and MUST NOT throw a parameter-conflict error.

#### Scenario: Single page plus date filter

- **WHEN** the caller invokes `getChatHistory(chatId:, limit: 100, sinceDate: <2026-04-10>, maxMessages: nil)`
- **THEN** the method performs a single TDLib call requesting 100 messages
- **AND** returns exactly the subset of the 100 fetched messages whose `date >= 2026-04-10`

#### Scenario: Until date bound

- **WHEN** the caller invokes `getChatHistory(chatId:, maxMessages: 5000, untilDate: <2026-04-15>)`
- **THEN** the returned array excludes messages whose `date > 2026-04-15`


<!-- @trace
source: add-chat-history-export
updated: 2026-04-16
code:
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientDateFilterTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownSenderResolveTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownFormatTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientBackwardCompatTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MessageFilters.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientPaginationTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
-->

---
### Requirement: Backward-compatible single-page retrieval

When `maxMessages`, `sinceDate`, and `untilDate` are all nil, the `getChatHistory` library method SHALL behave identically to its prior implementation: a single TDLib `getChatHistory` call with the given `limit` and `fromMessageId`, returning the raw batch as a JSON array. No new per-message processing MUST occur on this code path.

#### Scenario: Legacy invocation unchanged

- **WHEN** existing code invokes `getChatHistory(chatId: 12345, limit: 50, fromMessageId: 0)` with no new parameters
- **THEN** the method performs exactly one TDLib call
- **AND** returns the raw messages JSON array without any additional filtering or transformation


<!-- @trace
source: add-chat-history-export
updated: 2026-04-16
code:
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientDateFilterTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownSenderResolveTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownFormatTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientBackwardCompatTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MessageFilters.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientPaginationTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
-->

---
### Requirement: `dump_chat_to_markdown` MCP tool

The `che-telegram-all-mcp` server SHALL register a new MCP tool named `dump_chat_to_markdown`. The tool schema MUST declare the following parameters:

- `chat_id` (integer, required): the Telegram chat identifier.
- `output_path` (string, required): absolute filesystem path where the Markdown file SHALL be written.
- `max_messages` (integer, optional): upper bound on messages to fetch.
- `since_date` (string, optional): ISO date `YYYY-MM-DD`, lower bound inclusive.
- `until_date` (string, optional): ISO date `YYYY-MM-DD`, upper bound inclusive.
- `self_label` (string, optional): label to use for outgoing messages; default `"我"`.

The tool SHALL NOT return the Markdown content in the response body. The response body SHALL be a JSON object containing `path`, `message_count`, `date_range`, and `senders` fields, plus an optional `warning` field and, when messages were left out because they had not reached Telegram, their number in `unsent_messages_skipped`.

#### Scenario: Successful dump

- **WHEN** an MCP client invokes `dump_chat_to_markdown(chat_id: 123456789, output_path: "/tmp/chat.md", max_messages: 1000, since_date: "2026-04-01")`
- **THEN** the server writes a Markdown file to `/tmp/chat.md`
- **AND** returns a JSON object with `path: "/tmp/chat.md"`, numeric `message_count`, a `date_range` object, and a `senders` array

#### Scenario: Missing required parameter

- **WHEN** an MCP client invokes `dump_chat_to_markdown(chat_id: 123)` without `output_path`
- **THEN** the server returns an error result indicating that `output_path` is required
- **AND** no file is created

#### Scenario: Dump summary after unsent messages were left out

- **WHEN** a dump leaves out messages that had not reached Telegram
- **THEN** the JSON object says how many, and `message_count` counts only the messages written

##### Example: the count in the summary

| Messages in the dumped range | `message_count` | `unsent_messages_skipped` |
| ---------------------------- | --------------- | ------------------------- |
| one sent | 1 | absent |
| one sent, one failed | 1 | 1 |
| one sent, one failed, one still being sent | 1 | 2 |

---
### Requirement: `get_chat_history` MCP tool supports filtering and auto-pagination

The `get_chat_history` MCP tool SHALL expose ten parameters: `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`, `since_last_read`, `allow_gap`. Only `chat_id` is required; all others are optional. `format` and `utc_offset` select the output format defined by "`get_chat_history` line format"; they SHALL NOT change which messages are returned. `since_last_read` and `allow_gap` are defined by the `telegram-chat-cache` capability; when `since_last_read` is absent or false, the tool SHALL behave as this requirement describes.

When `from_message_id` is 0 (latest) and `max_messages` is not specified, the tool SHALL default `max_messages` to `limit` to trigger bulk pagination, working around TDLib's partial first-page behavior. When `from_message_id` is non-zero, the tool SHALL perform a single TDLib call (backward-compatible manual pagination).

> **History**: Prior to #3/#4, this tool was a thin wrapper with exactly three parameters. The constraint was relaxed to fix the first-page bug (#3) and expose TDLibClient's existing date filtering and pagination capabilities (#4). #100 added `format` and `utc_offset` for a shorter result, and later `since_last_read` for only the messages that are new, with `allow_gap` for a backlog larger than one call reads.

#### Scenario: Schema with ten properties

- **WHEN** an MCP client requests the tool list
- **THEN** the `get_chat_history` tool entry lists `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`, `since_last_read`, `allow_gap` as properties
- **AND** only `chat_id` is required

##### Example: the ten properties

- **GIVEN** the tool list the server defines
- **WHEN** the `get_chat_history` entry is read
- **THEN** its properties are exactly `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`, `since_last_read` and `allow_gap`, and its required list is exactly `chat_id`

#### Scenario: Auto-pagination for latest messages

- **WHEN** an MCP client invokes `get_chat_history(chat_id: 123, limit: 50)` (from_message_id defaults to 0)
- **THEN** the server uses bulk pagination (maxMessages=50) to ensure up to 50 messages are returned
- **AND** returns the message JSON array

#### Scenario: Manual pagination unchanged

- **WHEN** an MCP client invokes `get_chat_history(chat_id: 123, limit: 50, from_message_id: 999)`
- **THEN** the server performs one TDLib call
- **AND** returns the raw message JSON array without auto-pagination

---
### Requirement: Batch sender resolution with fallback

Before formatting Markdown output, the `dump_chat_to_markdown` implementation SHALL collect the set of unique `sender.user_id` values referenced by the fetched messages, then resolve each unique id to a display name by invoking TDLib `getUser` at most once per unique id. Resolved names MUST be cached for the duration of the dump operation.

When a `getUser` call fails for any reason (blocked user, deleted account, privacy restriction, network error), the implementation SHALL substitute a fallback display name formatted as `User <id>` (where `<id>` is the numeric user id). The dump operation MUST NOT abort because of an individual `getUser` failure.

#### Scenario: One call per unique sender

- **WHEN** the dump operation processes 1000 messages from a chat with 3 unique senders
- **THEN** exactly 3 `getUser` calls are issued
- **AND** all 1000 messages use the cached names

#### Scenario: Sender resolution failure

- **WHEN** `getUser(user_id: 999)` returns an error for a sender referenced in the messages
- **THEN** messages from user 999 are rendered with display name `User 999`
- **AND** the dump operation completes successfully


<!-- @trace
source: add-chat-history-export
updated: 2026-04-16
code:
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientDateFilterTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownSenderResolveTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownFormatTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientBackwardCompatTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MessageFilters.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientPaginationTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
-->

---
### Requirement: Markdown output format

The Markdown file produced by `dump_chat_to_markdown` SHALL conform to the following structure:

- A level-1 heading with chat identifier, e.g. `# 對話：<chat title> (chat_id=<id>)`.
- A metadata line listing export timestamp, total message count, and active date range.
- A horizontal rule (`---`) separating metadata from content.
- Level-2 headings per calendar day in local timezone, formatted `## YYYY-MM-DD`, in chronological order (oldest day first within the exported range).
- Each message rendered as `**HH:mm <sender>**：` followed by a newline and the message body on the next line(s).
- Outgoing messages MUST use the configured `self_label` value as `<sender>`.
- Non-text message types MUST render as bracketed placeholders: `[photo]`, `[voice]`, `[video]`, `[video_note]`, `[sticker]`, `[document]`, `[location]`, `[animation]`, `[poll]`, `[audio]`; a message of type `other` MUST render as "Labels of messages of type other" defines, and a message whose type is none of these, such as `unknown` from the local cache, as `[other]`. The placeholder MUST be followed by a space and the message's inline detail when it has one, and, for a poll, by its option lines. The detail of a non-text message is determined by its type (for `other`, by "Labels of messages of type other"): for `poll`, the inline detail is the poll's `question` (its own line breaks kept), followed by one line `- <option>` for each non-empty entry of `options`, in order, with line breaks inside an option (a CR, an LF or a CR LF, found by Unicode scalar whatever follows it) written as spaces; for `sticker`, the inline detail is its `emoji`; for `location`, the inline detail is `<latitude>,<longitude>` when both are finite numbers, each written in plain decimal notation with the fewest digits that reproduce TDLib's value exactly (no rounding and no exponent); for any other non-text type, the inline detail is its `caption` (photo, video, voice note, document, animation, audio), with the caption's own line breaks kept. An absent or empty inline detail MUST be treated as none. A dump answered from TDLib's local cache has no captions, no poll, sticker or location details and no details of a message of type `other`, because that reader does not decode them (the `telegram-local-reader` capability omits a field it cannot determine).
- Consecutive messages from the same sender MUST each retain their own timestamp line; the implementation MUST NOT merge them into a single block.

#### Scenario: Text message formatting

- **WHEN** an outgoing text message "會議幾點開始？" is sent at 2026-04-14 14:32 local time
- **AND** `self_label` is `"我"`
- **THEN** the Markdown output contains `**14:32 我**：\n會議幾點開始？` under the `## 2026-04-14` heading

#### Scenario: Photo placeholder

- **WHEN** a message of type `messagePhoto` with no caption (TDLib's caption text is empty) is encountered
- **THEN** the Markdown body for that message is exactly `[photo]`

#### Scenario: Caption kept

- **WHEN** a message of type `messagePhoto` has the caption `menu`
- **THEN** the Markdown body for that message is exactly `[photo] menu`

#### Scenario: Poll with its options

- **WHEN** a poll message asks `Lunch?` with the options `Noodles` and `Rice`
- **THEN** the Markdown body for that message is exactly `[poll] Lunch?\n- Noodles\n- Rice`

#### Scenario: Sticker and location details

- **WHEN** a sticker message has the emoji `😀` and a location message is at latitude 25.0478 and longitude 121.5319
- **THEN** their Markdown bodies are exactly `[sticker] 😀` and `[location] 25.0478,121.5319`

#### Scenario: Coordinate near zero

- **WHEN** a location message is at latitude 0.00001 and longitude -0.5
- **THEN** the Markdown body for that message is exactly `[location] 0.00001,-0.5`

#### Scenario: Poll from the local cache

- **WHEN** `dump_chat_to_markdown` is answered from TDLib's local cache and the chat holds a poll message
- **THEN** the Markdown body for that message is exactly `[poll]`

#### Scenario: Message of type other

- **WHEN** the exported range holds messages of type `other`
- **THEN** each says what it is wherever its `content_type` is known

##### Example: a dump with a contact and a one-emoji message

- **GIVEN** three messages from `Alex` sent at 09:05, 09:06 and 09:07 local time: a `messageContact` for `Ann Lee`, a `messageAnimatedEmoji` with the emoji `👍`, and one of type `unknown`
- **WHEN** they are written as Markdown
- **THEN** the day section holds, in order, `**09:05 Alex**：\n[contact] Ann Lee`, `**09:06 Alex**：\n👍` and `**09:07 Alex**：\n[other]`

#### Scenario: Message of type other from the local cache

- **WHEN** `dump_chat_to_markdown` is answered from TDLib's local cache and the chat holds messages of type `other`
- **THEN** each gets the label its `content_type` gives, without a detail, and `[other]` when the reader gives no `content_type`

##### Example: a cached contact, a cached dice and a hidden topic

- **GIVEN** the cache holds, each in a chat of its own, a `Contact` message, a `Dice` message whose flag word is 0, and a `TopicEdit` message whose flag word is 0
- **WHEN** each chat is dumped from the local cache
- **THEN** the bodies are exactly `[contact]`, `[dice]` and `[other]`

#### Scenario: Day heading chronological order

- **WHEN** the exported range spans 2026-04-12 through 2026-04-14
- **THEN** day headings appear in the order `## 2026-04-12`, `## 2026-04-13`, `## 2026-04-14`

---
### Requirement: Output path validation and error reporting

Before fetching messages, the `dump_chat_to_markdown` implementation SHALL validate `output_path` in two stages. If either stage fails, the tool MUST return an error result and MUST NOT issue any TDLib call or local-cache read for message retrieval (PsychQuant/che-msg#21).

First, argument parsing SHALL refuse an `output_path` that:

- is not an absolute path, that is, does not begin with `/` (`~` is not expanded, and an empty string is refused);
- contains a `..` path component (a component that is exactly `..`; names such as `..md` are allowed);
- does not end in `.md` in any letter case (`.md`, `.MD`, `.Md`, `.mD`; a trailing `/` is not a match).

The rules SHALL be checked in that order, and the error message SHALL name the failed rule and quote the given value.

In every check of this requirement, a path SHALL be read as the operating system reads it: by Unicode scalar. A path is absolute when its first scalar is `/` (U+002F); its components are separated at every `/` scalar, including a `/` followed by a combining mark or another scalar that joins it into one user-perceived character (for example U+0301, U+200D, U+FE0F, U+034F); and components are compared scalar for scalar, not by canonical equivalence.

Second, before writing, the implementation SHALL verify that the parent directory of `output_path` exists and is writable by the current process. If it is not, the implementation MUST throw a distinguishable error (not a generic IO error) with the invalid path included in the error payload.

When the server process starts with the environment variable `CHE_TELEGRAM_ALL_EXPORT_ROOT` set to a non-empty value, the implementation SHALL also, before the parent-directory check, restrict `output_path` to that root:

- The root SHALL be resolved with symbolic links followed. A root that is not an absolute path to an existing directory SHALL make every dump fail with an error naming the configured root; the setting MUST NOT be ignored.
- `output_path` SHALL be resolved by following symbolic links on its longest existing prefix (an existing symbolic link counts as existing, even when it points nowhere) and appending the remaining components.
- The dump SHALL be refused, with an error naming both the path and the configured root, when the resolved path does not lie strictly inside the resolved root, when a remaining component is `..`, when the existing prefix cannot be resolved (for example a dangling symbolic link or a loop), when a prefix cannot be examined for any reason other than not existing, or when the path contains a NUL character.

When `CHE_TELEGRAM_ALL_EXPORT_ROOT` is unset or empty, no root restriction SHALL apply. The value SHALL NOT be trimmed: a value made only of spaces is not empty, is not an absolute path, and so refuses every dump. The server SHALL read the variable once, at startup.

Both write paths of `dump_chat_to_markdown` SHALL apply these checks: TDLib mode, and the local-cache reader used while another process holds TDLib. The root restriction SHALL NOT apply to `archive_chat_to_markdown` or `download_message_media`, whose `output_dir` is chosen per workspace, and none of these checks SHALL apply to the `telegram-all history --dump-markdown` CLI flag.

#### Scenario: Parent directory missing

- **WHEN** `dump_chat_to_markdown(output_path: "/nonexistent/dir/chat.md")` is invoked and `CHE_TELEGRAM_ALL_EXPORT_ROOT` is unset
- **THEN** the tool returns an error result naming the invalid path `/nonexistent/dir/chat.md`
- **AND** no TDLib message fetch is attempted

#### Scenario: Writable path succeeds

- **WHEN** `dump_chat_to_markdown(output_path: "/tmp/chat.md")` is invoked, `/tmp` is writable, and `CHE_TELEGRAM_ALL_EXPORT_ROOT` is unset
- **THEN** validation passes and message fetching proceeds

#### Scenario: Relative path refused

- **WHEN** `dump_chat_to_markdown(chat_id: 123, output_path: "chat.md")` is invoked
- **THEN** the tool returns an error result `Error: output_path must be an absolute path; got "chat.md"`
- **AND** no message is fetched and no file is written

#### Scenario: Traversal component refused

- **WHEN** `dump_chat_to_markdown(chat_id: 123, output_path: "/tmp/exports/../../Users/me/notes.md")` is invoked
- **THEN** the tool returns an error result stating that `output_path` must not contain `..` components, quoting the given value
- **AND** no message is fetched

#### Scenario: Traversal hidden behind a combining mark refused

- **WHEN** `dump_chat_to_markdown(chat_id: 123, output_path: "/tmp/.." + "/" + U+0301 + "esc.md")` is invoked, where the second `/` and U+0301 form one user-perceived character
- **THEN** the tool returns an error result stating that `output_path` must not contain `..` components
- **AND** nothing is written to `/` + U+0301 + `esc.md`

#### Scenario: Non-Markdown target refused

- **WHEN** `dump_chat_to_markdown(chat_id: 123, output_path: "/Users/me/.zshrc")` is invoked
- **THEN** the tool returns an error result `Error: output_path must end in .md; got "/Users/me/.zshrc"`
- **AND** `/Users/me/.zshrc` is left unchanged

#### Scenario: Upper-case extension accepted

- **WHEN** `dump_chat_to_markdown(chat_id: 123, output_path: "/tmp/CHAT.MD")` is invoked and `/tmp` is writable
- **THEN** argument parsing accepts the path and message fetching proceeds

#### Scenario: Path inside the export root accepted

- **WHEN** the server started with `CHE_TELEGRAM_ALL_EXPORT_ROOT=/Users/me/exports`, the directory `/Users/me/exports/2026` exists, and `dump_chat_to_markdown(chat_id: 123, output_path: "/Users/me/exports/2026/chat.md")` is invoked
- **THEN** validation passes and message fetching proceeds

#### Scenario: Path outside the export root refused

- **WHEN** the server started with `CHE_TELEGRAM_ALL_EXPORT_ROOT=/Users/me/exports` and `dump_chat_to_markdown(chat_id: 123, output_path: "/tmp/chat.md")` is invoked
- **THEN** the tool returns an error result naming `/tmp/chat.md` and the root `/Users/me/exports`
- **AND** no message is fetched and no file is written

#### Scenario: Symbolic link escape refused

- **WHEN** the server started with `CHE_TELEGRAM_ALL_EXPORT_ROOT=/Users/me/exports`, `/Users/me/exports/link` is a symbolic link to `/Users/me/.config`, and `dump_chat_to_markdown(chat_id: 123, output_path: "/Users/me/exports/link/chat.md")` is invoked
- **THEN** the tool returns an error result naming the path and the root
- **AND** nothing is written under `/Users/me/.config`

#### Scenario: Root escape hidden behind a combining mark refused

- **WHEN** the server started with `CHE_TELEGRAM_ALL_EXPORT_ROOT=/Users/me/exports`, `/Users/me/exports/link` is a symbolic link to `/Users/me/.config`, and `dump_chat_to_markdown` is invoked with `output_path` `/Users/me/exports/link` + "/" + U+0301 + `x.md`
- **THEN** the tool returns an error result naming the path and the root
- **AND** nothing is written under `/Users/me/.config`

#### Scenario: Unusable export root refuses every dump

- **WHEN** the server started with `CHE_TELEGRAM_ALL_EXPORT_ROOT=exports` (a relative path), with a value made only of spaces, or with the path of a directory that does not exist, and `dump_chat_to_markdown` is invoked with any `output_path`
- **THEN** the tool returns an error result naming the configured root
- **AND** no message is fetched

#### Scenario: Local-cache dump honours the export root

- **WHEN** another process holds TDLib, the server started with `CHE_TELEGRAM_ALL_EXPORT_ROOT=/Users/me/exports`, and `dump_chat_to_markdown(chat_id: 123, output_path: "/tmp/chat.md")` is invoked
- **THEN** the tool returns an error result naming the path and the root
- **AND** the local cache is not read and no file is written

---
### Requirement: Secret chat history warning

When the target chat type is `chatTypeSecret`, the `dump_chat_to_markdown` implementation SHALL still attempt to fetch and export whatever messages TDLib returns locally, and MUST include a `warning` field in the JSON response explaining that secret chat history is device-local and the export is partial.

#### Scenario: Secret chat dump

- **WHEN** `dump_chat_to_markdown` targets a chat whose type is `chatTypeSecret`
- **THEN** the tool completes with whatever local messages are available
- **AND** the response JSON object contains a `warning` field stating that secret chats store history only on-device and the dump is partial

<!-- @trace
source: add-chat-history-export
updated: 2026-04-16
code:
  - .agents/skills/spectra-debug/SKILL.md
  - .agents/skills/spectra-ask/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift
  - .agents/skills/spectra-archive/SKILL.md
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientDateFilterTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownSenderResolveTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownFormatTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-audit/SKILL.md
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientBackwardCompatTests.swift
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MessageFilters.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientPaginationTests.swift
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
-->

---
### Requirement: Message objects carry poll, sticker and location details

In TDLib mode, every message object the server returns (from `get_chat_history`, `search_messages` and any other tool that returns messages) SHALL carry, besides `id`, `chat_id`, `date`, `sender`, `is_outgoing` and `type`: for `type` `poll`, `question` (the text of the poll's question) and `options` (an array holding the text of each answer option, in the poll's order); for `type` `sticker`, `emoji`; for `type` `location`, `latitude` and `longitude` as JSON numbers, as TDLib reports them. Vote counts, the chosen options and a quiz's correct answer SHALL NOT be included. Message objects answered from TDLib's local cache omit these fields, because the local reader does not decode them.

#### Scenario: Poll options in the message JSON

- **WHEN** `get_chat_history` returns message 7000, a poll asking `Lunch?` with the options `Noodles` and `Rice`
- **THEN** its message object has `"type":"poll"`, `"question":"Lunch?"` and `"options":["Noodles","Rice"]`

#### Scenario: Location in the message JSON

- **WHEN** `get_chat_history` returns a location message at latitude 25.0478 and longitude 121.5319
- **THEN** its message object has `"type":"location"`, `"latitude":25.0478` and `"longitude":121.5319`

---
### Requirement: Message objects of type other name their TDLib content

In TDLib mode, a message object whose `type` is `other` SHALL carry `content_type`, the TDLib constructor name of the message's content (for example `messageContact`). For these seven kinds, and no other, it SHALL also carry the fields listed: `messageContact` — `contact_name` and `contact_user_id`; `messageDice` — `emoji` and `value`; `messageCall` — `duration`, `is_video` and `discard_reason`; `messageStory` — `story_poster_chat_id`, `story_id` and `via_mention`; `messageVenue` — `title`, `address`, `latitude` and `longitude`; `messageAnimatedEmoji` — `emoji`; `messagePinMessage` — `pinned_message_id`. A contact's phone number and vCard SHALL NOT be included. TDLib writes 0 for a `contact_user_id` or `pinned_message_id` it does not know and for the `value` of a dice that has no final state yet; each of these three fields SHALL be left out when it is 0.

`content_type` and `discard_reason` SHALL be a constructor name only: an ASCII lower-case letter followed by nothing but ASCII letters and digits. When the server cannot read such a name, the field SHALL be `unknown`; text printed from the content itself SHALL NOT appear in it.

A field that comes from the content, of any `type`, SHALL NOT replace the message's own `id`, `chat_id`, `date`, `sender` or `is_outgoing`, or its `file`.

The descriptions of the tools `get_chat_history` and `search_messages` SHALL say that a message of type `other` carries `content_type`, because an MCP client reads the tool list and not the README.

#### Scenario: Contact in the message JSON

- **WHEN** `get_chat_history` returns a message that shares a contact
- **THEN** its message object says that it is a contact and whose, without the phone number or the vCard

##### Example: a shared contact

- **GIVEN** a message whose content is `messageContact` for `Ann` `Lee`, user id 42, with a phone number and a vCard
- **WHEN** its content fields are read
- **THEN** they are `type` `other`, `content_type` `messageContact`, `contact_name` `Ann Lee` and `contact_user_id` 42, and nothing else

#### Scenario: Name that cannot be read

- **WHEN** a content value gives no constructor name, as it could after a change in the TDLib binding
- **THEN** the name is reported as `unknown`

##### Example: a printed payload is never a name

- **GIVEN** a value that is not an enum case and prints as `Contact(phoneNumber: "+15550100")`, one that prints as the single word `ann`, and enum cases that print as `messageContact` followed by a line break and as `messageÉcole`
- **WHEN** their constructor names are read
- **THEN** each is `unknown`

#### Scenario: Dice without a final state

- **WHEN** a dice message is returned while TDLib gives its value as 0
- **THEN** its message object has no `value`

##### Example: a dice before and after it settles

- **GIVEN** two `messageDice` contents with the emoji `🎲`, one with the value 0 and one with the value 5
- **WHEN** their content fields are read
- **THEN** the first has `emoji` `🎲` and no `value`, and the second has `emoji` `🎲` and `value` 5

#### Scenario: Content field named like a message field

- **WHEN** a content field has the same name as one of the message's own fields
- **THEN** the message's own value stays

##### Example: the message's own id stays

- **GIVEN** a message with `id` 5 and `chat_id` 777, and content fields `id` 9 and `title` `Cafe`
- **WHEN** the message object is built
- **THEN** it has `id` 5, `chat_id` 777 and `title` `Cafe`

#### Scenario: Tool list names the field

- **WHEN** an MCP client lists the tools
- **THEN** it can learn of `content_type` without the README

##### Example: both reading tools describe content_type

- **GIVEN** the server's tool list
- **WHEN** the descriptions of `get_chat_history` and `search_messages` are read
- **THEN** each contains `content_type` and `other`

---
### Requirement: Labels of messages of type other

In every Markdown file the server writes — the dump of `dump_chat_to_markdown` and the day files of `archive_chat_to_markdown` — the body of a message whose `type` is `other` SHALL be determined by its `content_type` as in this table, and by nothing else:

| `content_type` | Body |
| --- | --- |
| `messageAnimatedEmoji` | its `emoji` alone, without a label, so that it reads like the text message it is in the local cache |
| `messageContact` | `[contact]`, with the detail `contact_name` |
| `messageVenue` | `[venue]`, with the detail `title` and `address`, joined by `, ` |
| `messageDice` | `[dice]`, with the detail `emoji` and `value`, joined by a space |
| `messageCall` | `[call]` |
| `messageStory` | `[story]` |
| `messagePinMessage` | `[pin]` |
| any other constructor name | `[other: <content_type>]` |
| none, or a value that is not an ASCII lower-case letter followed by nothing but ASCII letters and digits | `[other]` |

The table is closed: a new short label needs a change of this requirement. A detail SHALL follow its label after one space. A field that is missing or empty, or a `value` that is not a whole number, SHALL be left out together with its separator, and when no field is left the body SHALL be the label alone; a `messageAnimatedEmoji` without an emoji SHALL be `[other: messageAnimatedEmoji]`, so that no body is empty. A CR, an LF or a CR LF in a contact's name, a venue's title or address, or a dice's emoji SHALL be written as a space, found by Unicode scalar whatever follows it. The two files SHALL write the same body for the same message; the day file's own rule for body lines that look like an anchor or a block header applies on top.

#### Scenario: Unmapped content in Markdown

- **WHEN** a message of type `other` is written to a dump or a day file
- **THEN** its body says what the message is as far as its `content_type` tells

##### Example: the body of each kind

- **GIVEN** messages of type `other` with the fields in this table

| Fields | Body |
| --- | --- |
| `messageAnimatedEmoji`, `emoji` `👍` | `👍` |
| `messageContact`, `contact_name` `Ann Lee` | `[contact] Ann Lee` |
| `messageVenue`, `title` `Cafe`, `address` `1 Main St` | `[venue] Cafe, 1 Main St` |
| `messageDice`, `emoji` `🎲`, `value` 5 | `[dice] 🎲 5` |
| `messageCall`, `duration` 60 | `[call]` |
| `messageStory`, `story_id` 7 | `[story]` |
| `messagePinMessage`, `pinned_message_id` 5242880 | `[pin]` |
| `messageScreenshotTaken` | `[other: messageScreenshotTaken]` |
| no `content_type` | `[other]` |

- **WHEN** each is written to a dump and to a day file
- **THEN** both bodies are the one in the table

#### Scenario: Fields that are missing

- **WHEN** a message of type `other` lacks a field of its detail, as one from the local cache lacks all of them
- **THEN** what is there is written, and no separator is left over

##### Example: missing and empty fields

- **GIVEN** a `messageContact` without a name and one with an empty name, a `messageVenue` with only the title `Cafe` and one with only the address `1 Main St`, a `messageDice` with the emoji `🎲` and no `value`, one with `value` 5 and no emoji, and a `messageAnimatedEmoji` without an emoji
- **WHEN** their bodies are written
- **THEN** they are `[contact]`, `[contact]`, `[venue] Cafe`, `[venue] 1 Main St`, `[dice] 🎲`, `[dice] 5` and `[other: messageAnimatedEmoji]`

#### Scenario: Line break in a detail

- **WHEN** a contact's name or a venue's title or address contains a line break
- **THEN** the body stays on one line

##### Example: a name that would start a block

- **GIVEN** a `messageContact` named `Ann`, an LF, U+0301 and `<!-- msg:9 -->`
- **WHEN** it is written to a day file as message 10
- **THEN** its body is one line, and parsing the day file finds only the block of message 10

#### Scenario: Value that is not a constructor name

- **WHEN** `content_type` holds text that is not shaped like a constructor name
- **THEN** that text is not written

##### Example: a printed payload is not a label

- **GIVEN** a message of type `other` whose `content_type` is `Contact(phoneNumber: "+15550100")`
- **WHEN** its body is written
- **THEN** it is `[other]`

---
### Requirement: A dump is not written inside a .claude directory

`dump_chat_to_markdown` SHALL refuse an `output_path` when any of its components is `.claude`, compared without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved; no other directory name is refused. A path that names an item by inode, `/.vol/<device>/<inode>`, SHALL be judged by the path of the item it names, in this check, in the check for agent instruction files and in the check of the root. The refusal SHALL apply in TDLib mode and in the local-cache reader alike, and whether or not `CHE_TELEGRAM_ALL_EXPORT_ROOT` is set. When the root is set, its own checks SHALL come first. The refusal SHALL come before any TDLib call or local-cache read for the dump, and SHALL NOT write, change or create any file. The error SHALL say that the path is inside, or leads into, a `.claude` directory, that Claude Code loads `.md` files there as instructions, and that nothing was written, before it quotes the path. The `telegram-all history --dump-markdown` CLI flag SHALL refuse the same paths, reading a relative path from the current directory, and SHALL check the path before it reads the API credentials, takes the TDLib lock or waits for the login.

#### Scenario: Dump path inside a .claude directory

- **WHEN** `dump_chat_to_markdown` is called with an `output_path` that is inside or leads into a directory named `.claude`
- **THEN** the result has `isError: true` and names the `.claude` directory and the reason, no message is read, and nothing is written

##### Example: which dump paths are refused

Paths under a scratch directory in which every parent directory exists, `link` is a symbolic link to `project/.claude/rules`, and `project/.claude/rules/kept.md` is an existing file. The outcome is the same in TDLib mode and from the local cache, and with `CHE_TELEGRAM_ALL_EXPORT_ROOT` unset or set to the scratch directory:

| `output_path` | Outcome |
| --- | --- |
| `project/.claude/x.md` | refused |
| `project/.claude/rules/x.md` | refused |
| `project/.claude/rules/kept.md` | refused, the file is unchanged |
| `other/.Claude/rules/x.md` | refused |
| `link/x.md` | refused |
| `project/x.md` | not refused |
| `project/.claude-notes/x.md` | not refused |
| `project/claude/x.md` | not refused |

#### Scenario: Dump path that names a directory by its inode

- **WHEN** the dump path goes through `/.vol/<device>/<inode>`
- **THEN** it is refused or accepted as the path of the item with that inode would be

##### Example: which inode paths are refused

Under a scratch directory, `project/link` is a symbolic link to `project/.claude/rules`, `project/chat.md` one to `project/AGENTS.md`, and `inode(d)` stands for `/.vol/<device>/<inode>` of the directory `d`:

| Dump path | `CHE_TELEGRAM_ALL_EXPORT_ROOT` | Outcome |
| --- | --- | --- |
| `inode(project/.claude/rules)/x.md` | unset | refused, names the `.claude` directory |
| `inode(project)/link/x.md` | unset | refused, names the `.claude` directory |
| `/.nofollow` + `inode(project/.claude/rules)/x.md` | unset | refused, names the `.claude` directory |
| `inode(project)/chat.md` | unset | refused as an agent instruction file |
| `inode(project)/x.md` | unset, or `project` | not refused |
| `inode(outside)/x.md` | `project` | refused as outside the root |

#### Scenario: Dump from the command line inside a .claude directory

- **WHEN** `telegram-all history --dump-markdown` is given a path that is inside a directory named `.claude`
- **THEN** the command fails with the same error and writes no file

##### Example: a relative path

- **GIVEN** a directory `project/.claude/rules`
- **WHEN** the dump path is `x.md` and the current directory is `project/.claude/rules`, and then `project`
- **THEN** the path is refused in the first and accepted in the second

##### Example: the path is checked before the credentials and the login

`TELEGRAM_API_ID` and `TELEGRAM_API_HASH` are not set; the paths are under a scratch directory that holds `.claude/`:

| `--dump-markdown` | Error |
| --- | --- |
| `.claude/x.md` | the `.claude` directory |
| `CLAUDE.md` | a file AI agents load as instructions |
| `missing/x.md`, where `missing` does not exist | the path is not writable |
| `x.md`, or no `--dump-markdown` | the credentials are not set |

---
### Requirement: A dump is not written to an agent instruction file

`dump_chat_to_markdown` SHALL refuse an `output_path` whose final component is `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md`, compared by Unicode case folding, so without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved. The four names are a closed list: no other file name is refused by this rule. The refusal SHALL apply in every directory, in TDLib mode and in the local-cache reader alike, and whether or not `CHE_TELEGRAM_ALL_EXPORT_ROOT` is set, after the checks of the root and of `.claude` directories. It SHALL come before any TDLib call or local-cache read for the dump, and SHALL NOT write, change or create any file. The error SHALL name the four file names, say that AI agents load them as instructions, and say that nothing was written, before it quotes the path. The `telegram-all history --dump-markdown` CLI flag SHALL refuse the same paths, reading a relative path from the current directory.

#### Scenario: Dump path names an agent instruction file

- **WHEN** `dump_chat_to_markdown` is called with an `output_path` whose file name is one of the four, or that is a symbolic link to such a file
- **THEN** the result has `isError: true` and names the reason, no message is read, and nothing is written

##### Example: which file names are refused

Paths under a scratch directory in which every parent directory exists, `kept/CLAUDE.md` is an existing file, `project/chat.md` is a symbolic link to it, and `notes/CLAUDE.md` is a directory. The outcome is the same in TDLib mode and from the local cache, and with `CHE_TELEGRAM_ALL_EXPORT_ROOT` unset or set to the scratch directory:

| `output_path` | Outcome |
| --- | --- |
| `project/CLAUDE.md` | refused |
| `project/CLAUDE.local.md` | refused |
| `project/AGENTS.md` | refused |
| `project/GEMINI.md` | refused |
| `project/claude.md` | refused |
| `project/Agents.md` | refused |
| `project/AGENT` U+017F `.md` | refused |
| `kept/CLAUDE.md` | refused, the file is unchanged |
| `project/chat.md` | refused, the link and its target are unchanged |
| `project/_CLAUDE.md` | not refused |
| `project/CLAUDE-notes.md` | not refused |
| `project/SKILL.md` | not refused |
| `notes/CLAUDE.md/x.md` | not refused |

#### Scenario: Dump from the command line to an agent instruction file

- **WHEN** `telegram-all history --dump-markdown` is given a path whose file name is one of the four
- **THEN** the command fails with the same error and writes no file

##### Example: bare and relative names

- **WHEN** the dump path is `CLAUDE.md`, `./agents.md` or `CLAUDE.md/`
- **THEN** it is refused

---
### Requirement: `get_chat_history` line format

`get_chat_history` SHALL accept an optional `format` argument whose value is `json` or `lines`; an absent or null `format` SHALL mean `json`. With `json`, the result SHALL be identical to the result of the same call without `format`. Any other value, or a value that is not a string, SHALL produce an error result naming `format` before TDLib or the local cache is read.

With `lines`, the first content item SHALL be plain text with one line per message, in the order the JSON array of the same call would list the messages, lines separated by a single LF and no trailing LF. Each line SHALL be `<id> <time> <direction> <body>`, where:

- `<id>` is the message id;
- `<time>` is the message date as `YYYY-MM-DDTHH:MM:SS±HH:MM` at `utc_offset`, or `-` when the message has no date;
- `<direction>` is `out-pending` or `out-failed` for a message with a `sending_state`, whatever its `is_outgoing` (the local cache stores what you send to yourself as not outgoing); otherwise `out` when `is_outgoing` is true, `in` when it is false, and `?` when the message has no `is_outgoing`. When the message has a `reply_to`, the reply mark follows it without a space: `>` and then `<message_id>` for a message of the same chat, `<chat_id>/<message_id>` for a message of another chat, `?` for a message TDLib gives no ids for, and `story` for a story;
- `<body>` is the message's body as "Markdown output format" and "Labels of messages of type other" define it, with `[<type>]`, the message's `type` value, as the label of every non-text type: the `text` of a text message, a label followed by one space and the caption of a photo that has one, a poll's question and one `- <option>` line per option, a sticker's emoji, a location's coordinates, and for type `other` the label its `content_type` gives.

Inside a body or a display name, each backslash SHALL be written as `\\` and each line break as the two characters `\n`, so that one message is one line whatever its text holds. Line breaks SHALL be found by Unicode code point and are exactly these: CR LF as one, LF, CR, VT (U+000B), FF (U+000C), NEL (U+0085), LINE SEPARATOR (U+2028) and PARAGRAPH SEPARATOR (U+2029). Inside a display name, each colon SHALL also be written as `\:`, so the first colon of a line's `<body>` part that no backslash escapes ends the name, whatever name its owner chose. A line SHALL NOT have a part for the message's own `chat_id`. Apart from the text people wrote, the id of a chat stands only in the reply mark of a reply to a message of another chat, and where a chat is named as a sender.

In a private chat, a secret chat or a channel, lines SHALL NOT name the sender. In a basic group, a supergroup, or a chat whose type the server cannot determine, every line of a message that is not outgoing, has no `sending_state` and has a `sender` SHALL write the sender's display name followed by `: ` before the body, and the first line SHALL be `senders: ` followed by a compact JSON object with sorted keys that maps each display name, exactly as the lines write it, to the sender's id (`user_id` for a user, `chat_id` for a chat). The `senders` line SHALL be present only when at least one line names a sender.

A user's display name SHALL be the user's first and last name joined by one space, omitting an empty part; when the lookup fails or both parts are empty it SHALL be `User <user_id>`. A chat sender's display name SHALL be the chat's title, or `Chat <chat_id>` when the title cannot be determined. A display name SHALL be written as `<name> (<id>)`, with its sender's own id, in the lines and in the `senders` object when at least one of these holds, and as `<name>` otherwise:

- another sender in the result has the same display name as written;
- the name holds a parenthesis, `(` or `)`, with which it could end in another sender's id;
- the name holds a code point with the Unicode property Default_Ignorable_Code_Point, which is not visible, such as U+200B.

The server SHALL look up each distinct sender named in the lines at most once per call, SHALL NOT look up the sender of an outgoing message, and SHALL NOT look up senders in a private chat, a secret chat or a channel. A failed sender lookup SHALL NOT fail the call.

`utc_offset` SHALL be `+HH:MM` or `-HH:MM` with an absolute value of at most 18:00, the form `archive_chat_to_markdown` accepts; when it is absent or null, the server's current offset SHALL be used. `utc_offset` SHALL be accepted only together with `format: "lines"`; with `format` absent or `json`, or with a malformed value, the call SHALL return an error result naming `utc_offset`. `utc_offset` SHALL NOT change how `since_date` and `until_date` are interpreted.

When the call returns no messages, the first content item SHALL be the empty string. Content items after the first (the local-cache source note or the sync note, and the message-text notice, which stays last) SHALL be the same as with `json`.

#### Scenario: Default format is unchanged

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `format: "json"`
- **THEN** the result is identical to the result of the same call without `format`

##### Example: JSON is passed through

- **GIVEN** the JSON array a history call produced, and the three calls with no `format`, with `format` null and with `format: "json"`
- **WHEN** each call's answer is made from that array
- **THEN** each answer is that array character for character, and no chat and no sender is looked up

#### Scenario: A reply names its message

- **WHEN** a message in the result replies to another message or to a story
- **THEN** its direction carries the reply mark, and every other part of its line is the same as without the reply

##### Example: marks after the direction

A message of chat 777 received at Unix time 1760000000 with text "a", at `utc_offset` `+08:00`:

| `reply_to` | `is_outgoing`, `sending_state` | Line |
| --- | --- | --- |
| absent | false, absent | `6291456 2025-10-09T16:53:20+08:00 in a` |
| message 5242880 of chat 777 | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>5242880 a` |
| message 5242880 of chat 777, with a quote | true, absent | `6291456 2025-10-09T16:53:20+08:00 out>5242880 a` |
| message 5242880 of chat 777 | true, `failed` | `6291456 2025-10-09T16:53:20+08:00 out-failed>5242880 a` |
| message 1048576 of chat -1000000000043 | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>-1000000000043/1048576 a` |
| a message without ids | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>? a` |
| a story | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>story a` |

##### Example: a text that looks like a mark

- **GIVEN** private chat 777 with message 6291456, which replies to nothing, received at Unix time 1760000000 with text ">5242880 a", and message 7340032, which replies to message 5242880, received at the same time with text ">1 b"
- **WHEN** `get_chat_history` is called with `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the lines are `6291456 2025-10-09T16:53:20+08:00 in >5242880 a` and `7340032 2025-10-09T16:53:20+08:00 in>5242880 >1 b`: the mark is the part before the third space of the line

#### Scenario: Private chat as lines

- **WHEN** `get_chat_history` is called for a private chat with `format: "lines"`
- **THEN** each message is one line with its id, its time at `utc_offset`, `in` or `out` and its body, and no line contains the chat id or a sender

##### Example: three messages in private chat 777

- **GIVEN** chat 777 is private and holds, newest first: message 7340032 sent by the account at Unix time 1760172800 with text "see you" LF "bye"; message 6291456 received at 1760086400, a photo with caption "lunch"; message 5242880 received at 1760000000 with text "hello"
- **WHEN** `get_chat_history` is called with `chat_id` 777, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the three lines `7340032 2025-10-11T16:53:20+08:00 out see you\nbye`, `6291456 2025-10-10T16:53:20+08:00 in [photo] lunch` and `5242880 2025-10-09T16:53:20+08:00 in hello`, in that order

#### Scenario: Group chat as lines

- **WHEN** `get_chat_history` is called for a basic group or a supergroup with `format: "lines"`
- **THEN** the first line maps each named sender to its id, and each received message names its sender

##### Example: basic group -42

- **GIVEN** basic group -42 holds, newest first: message 3145728 sent by the account at Unix time 1760000200 with text "ok"; message 2097152 from user 1002 (first name "Bob", last name "Chen") at 1760000100 with text "bye"; message 1048576 from user 1001 (first name "Ada", last name "Lovelace") at 1760000000 with text "hello there"
- **WHEN** `get_chat_history` is called with `chat_id` -42, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the four lines `senders: {"Ada Lovelace":1001,"Bob Chen":1002}`, `3145728 2025-10-09T16:56:40+08:00 out ok`, `2097152 2025-10-09T16:55:00+08:00 in Bob Chen: bye` and `1048576 2025-10-09T16:53:20+08:00 in Ada Lovelace: hello there`

##### Example: display names

| Senders in the result | Line prefix | `senders` object |
| --- | --- | --- |
| user 1001 "Ada" "Lovelace" | `Ada Lovelace: ` | `{"Ada Lovelace":1001}` |
| user 1004 with both names empty | `User 1004: ` | `{"User 1004":1004}` |
| user 1005 whose lookup fails | `User 1005: ` | `{"User 1005":1005}` |
| chat -1000000000043 titled "Daily News" | `Daily News: ` | `{"Daily News":-1000000000043}` |
| users 1002 and 1003, both "Bob" "Chen" | `Bob Chen (1002): `, `Bob Chen (1003): ` | `{"Bob Chen (1002)":1002,"Bob Chen (1003)":1003}` |
| users 1002 and 1003, both "Bob" "Chen", and user 1006 "Bob" "Chen (1002)" | `Bob Chen (1002): `, `Bob Chen (1003): `, `Bob Chen (1002) (1006): ` | `{"Bob Chen (1002)":1002,"Bob Chen (1002) (1006)":1006,"Bob Chen (1003)":1003}` |

#### Scenario: A name cannot pass for another sender

- **WHEN** a member of a group has chosen a name that imitates another member's name, id or message
- **THEN** each line still tells which sender wrote it and where its body starts

##### Example: names that imitate

User 1001 is "Ada" "Lovelace". `<ZWSP>` stands for the character U+200B.

| Sender | Text | Line after `in ` | Key in the `senders` object |
| --- | --- | --- | --- |
| user 1001 | `yes: send it` | `Ada Lovelace: yes: send it` | `Ada Lovelace` |
| user 2001 "Ada" "Lovelace: yes" | `send it` | `Ada Lovelace\: yes: send it` | `Ada Lovelace\: yes` |
| user 2002 "Ada" "Lovelace (1001)" | `send it` | `Ada Lovelace (1001) (2002): send it` | `Ada Lovelace (1001) (2002)` |
| user 2003 "Ada" "Love`<ZWSP>`lace" | `send it` | `Ada Love<ZWSP>lace (2003): send it` | `Ada Love<ZWSP>lace (2003)` |

##### Example: every line gives back its sender and its body

- **GIVEN** 500 group histories of 1 to 6 received messages whose names and texts are drawn, with a fixed seed, from colons, spaces, backslashes, line breaks, parentheses, digits, U+200B, U+0301 and a few letters
- **WHEN** each is written with `format: "lines"` and read back: the key before the first colon that no backslash escapes, looked up in the `senders` object, and the text after it
- **THEN** every line gives the id of the message's sender and its text as written by "escapes"

#### Scenario: Senders are looked up once, and only where lines name them

- **WHEN** `get_chat_history` is called with `format: "lines"` in TDLib mode
- **THEN** each sender a line names is looked up once, and no other user or chat is looked up apart from the chat itself

##### Example: lookups by chat type

| Chat type | Messages, newest first | Users looked up | Chats looked up |
| --- | --- | --- | --- |
| private | received from 1001; sent by the account, 1000 | none | the chat |
| secret | received from 1001 | none | the chat |
| channel | received from chat -1000000000043 | none | the chat |
| basic group | sent by 1000; received from 1001, 1002, 1001 | 1001 and 1002, once each | the chat |
| supergroup | received from chat -1000000000043 twice, then from the chat itself | none | the chat and -1000000000043, once each |

#### Scenario: A message cannot start a line of its own

- **WHEN** a message's text or a sender's name holds a line break or a backslash
- **THEN** the message is still one line, and the break and the backslash can be told apart

##### Example: escapes

| Text | Body |
| --- | --- |
| `a` LF `b` | `a\nb` |
| `a` CR LF `b` | `a\nb` |
| `a` CR `b` | `a\nb` |
| `a` U+2028 `b` | `a\nb` |
| `a` U+0085 `b` | `a\nb` |
| `a` LF U+0301 `b` | `a\n` U+0301 `b` |
| `a\nb` (a backslash and an n) | `a\\nb` |

#### Scenario: Bodies of messages that are not text

- **WHEN** a message in the result is not a text message
- **THEN** its body is its label and the same detail that the archive's day files give it

##### Example: labels in lines

| Message | Body |
| --- | --- |
| `photo` without a caption | `[photo]` |
| `voice_note` with caption "memo" | `[voice_note] memo` |
| `sticker` with emoji 👍 | `[sticker] 👍` |
| `poll` "Lunch?" with options "Yes" and "No" | `[poll] Lunch?\n- Yes\n- No` |
| `location` 25.04, 121.61 | `[location] 25.04,121.61` |
| `other` with `content_type` `messageContact` and `contact_name` "Ann Lee" | `[contact] Ann Lee` |
| `other` with `content_type` `messageScreenshotTaken` | `[other: messageScreenshotTaken]` |

#### Scenario: Messages without a date or direction

- **WHEN** a message in the result has no `date` and no `is_outgoing` (a record the local cache cannot fully decode)
- **THEN** its line has `-` as the time and `?` as the direction, and its body is `[unknown]`

##### Example: an undecodable record

- **GIVEN** private chat 777 whose history is message 5242880 of type `unknown` with neither `date`, `sender` nor `is_outgoing`
- **WHEN** `get_chat_history` is called with `format: "lines"`
- **THEN** the first content item is `5242880 - ? [unknown]`

#### Scenario: Offset given without the line format

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `utc_offset: "+08:00"` and no `format`
- **THEN** the result is an error naming `utc_offset` and no messages are read

##### Example: format and utc_offset values

| `format` | `utc_offset` | Result |
| --- | --- | --- |
| absent, null or `json` | absent or null | JSON |
| `lines` | absent or null | lines at the server's offset |
| `lines` | `+08:00` | lines at 8 hours east |
| `lines` | `-18:00` | lines at 18 hours west |
| `csv`, `Lines`, the empty string or the number 1 | absent | an error naming `format` |
| absent or `json` | `+08:00` | an error naming `utc_offset` |
| `lines` | `+8`, `+18:01`, `0800` or the number 8 | an error naming `utc_offset` |

#### Scenario: Invalid format value

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `format: "csv"`
- **THEN** the result is an error naming `format` and no messages are read

#### Scenario: Empty history as lines

- **WHEN** `get_chat_history` with `format: "lines"` finds no messages
- **THEN** the first content item is the empty string

##### Example: no messages

- **GIVEN** a basic group whose history call returned the array `[]`
- **WHEN** the answer is made with `format: "lines"`
- **THEN** it is the empty string, and no chat and no sender is looked up

---
### Requirement: A dump stops when the messages cannot be read

When the history that a dump asks for is not a JSON list of messages, `dump_chat_to_markdown` SHALL fail with an error that says so, and SHALL NOT write or change the output file. It SHALL NOT report a dump of zero messages. An empty list is a chat without messages in the range, and SHALL still be written.

#### Scenario: History that is not a list of messages

- **WHEN** the history answer is not a JSON list of messages
- **THEN** the dump fails and the output file is not written

##### Example: an object instead of a list

| History answer | Result |
| -------------- | ------ |
| `{}` | the error `The chat history could not be read as a list of messages; nothing was written.`, and no file |
| `[]` | a file, and a summary with `"message_count":0` |

---
### Requirement: Messages that were not sent are marked

A message object in the answers of `get_chat_history` and `search_messages`, and in the `last_message` of a chat, SHALL carry `sending_state` when the message has not reached Telegram: `pending` while TDLib is still sending it, `failed` when sending it failed. A `failed` message can still be sent while the `send_document` or `send_photo` call that created it is running, and the descriptions of `get_chat_history` and `search_messages` SHALL say so. Every other message object SHALL NOT carry the field. An answer from the local cache SHALL carry `failed` for a message the cache stores as failed; TDLib does not store a message that is still being sent, so the cache has none. A record in which the reader could not read whether sending failed SHALL NOT carry the field; one whose content alone cannot be decoded carries it. The answers of `send_message` and `forward_messages` SHALL NOT carry `sending_state`, because their `status` tells the result.

#### Scenario: A failed file in the history

- **WHEN** a file could not be sent and `get_chat_history` is called for the chat
- **THEN** its message carries `sending_state` `failed`, and the messages that were sent carry no `sending_state`

##### Example: sending states

| TDLib's sending state | `sending_state` | Direction in `lines` |
| --------------------- | --------------- | -------------------- |
| none | absent | `out` |
| `messageSendingStatePending` | `pending` | `out-pending` |
| `messageSendingStateFailed` | `failed` | `out-failed` |

#### Scenario: A failed message in the local cache

- **WHEN** another process holds TDLib and the cache stores a message as failed
- **THEN** the answer from the local cache carries `sending_state` `failed` for it

##### Example: the stored flag

| Stored message | `sending_state` |
| -------------- | --------------- |
| outgoing, flag `is_failed_to_send` set | `failed` |
| outgoing, flag not set | absent |
| a record whose message id does not match | absent |
| flag set, content cannot be decoded (`type` `unknown`) | `failed` |

#### Scenario: Send answers keep their status alone

- **WHEN** `send_message` or `forward_messages` answers for a message TDLib returned as pending
- **THEN** the answer has `status` and no `sending_state`

##### Example: pending when created, sent when answered

- **GIVEN** a message object with `sending_state` `pending` and the result `sent(5001)`
- **WHEN** the answers of `send_message` and of `forward_messages` are built from it
- **THEN** both have `id` 5001 and `status` `sent`, and neither has `sending_state`

---
### Requirement: A dump leaves out messages that were not sent

A Markdown dump, whether from `dump_chat_to_markdown`, in TDLib mode or from the local cache, or from `telegram-all history --dump-markdown`, SHALL NOT write a message that carries `sending_state` as "Messages that were not sent are marked" defines it. The metadata line of the file, `message_count` and `senders` SHALL be those of the messages written. A message that is left out SHALL still count toward `max_messages`, which limits the messages read. The description of `dump_chat_to_markdown` SHALL say that such messages are left out.

#### Scenario: Unsent messages in the dumped range

- **WHEN** the dumped range holds a message that is still being sent and one whose sending failed
- **THEN** the file holds neither of them

##### Example: what a dump leaves out

- **GIVEN** message 9100, which was sent, 9200, still being sent, and 9201, which failed
- **WHEN** the chat is dumped
- **THEN** the file holds the text of 9100 alone, its metadata line says `訊息數：1`, and the summary has `message_count` 1 and `unsent_messages_skipped` 2

#### Scenario: Failed message in a dump from the local cache

- **WHEN** another process holds TDLib and the cache stores a message as failed
- **THEN** the dump from the local cache leaves it out and counts it

##### Example: a cached failed message

- **GIVEN** a chat whose cache holds one message that was sent and one stored as failed
- **WHEN** the chat is dumped from the local cache
- **THEN** the file holds only the sent one, and the summary has `message_count` 1 and `unsent_messages_skipped` 1

---
### Requirement: Message objects say what they reply to

In TDLib mode, these message objects SHALL carry `reply_to`, an object, when the message is a reply: those in the answers of the tools `get_chat_history` and `search_messages` and in the JSON of the commands `telegram-all history` and `telegram-all search`, and each `last_message` in the answers of `get_chats`, `search_chats` and `get_chat` and in the JSON of `telegram-all chats`. No other message object in the answer of a tool or in the output of a command SHALL carry the field. So the answers of `send_message`, `edit_message`, `forward_messages` and `create_group` and the output of `telegram-all send` SHALL NOT carry it, whether or not the message is a reply: TDLib answers a forward with a reply that names its message by a temporary id, which is gone once that message is sent, and a quote can be text other people wrote, which the other answers do not mark as such. `reply_to` SHALL hold `type` and, by its value, these fields and no other:

- `message`, for a reply to a message: `message_id` and `chat_id`, the message replied to and its chat, also when it is the chat of the reply; and `quote`, the text of the passage quoted from it, by the sender or by Telegram itself, when TDLib gives one that is not empty. TDLib writes 0 for an id it does not know; when either is 0, both SHALL be left out.
- `story`, for a reply to a story: `story_id` and `story_poster_chat_id`.

For a message with a `sending_state`, `message_id` can be temporary, as its own `id` is. A field that comes from the content SHALL NOT replace `reply_to`.

The local cache does not give what a message replies to. A message object answered from it SHALL NOT carry `reply_to`, and SHALL NOT say in another way whether the message is a reply; the source note of "Reader marks its results as coming from the local cache" says so for the whole answer. Because an MCP client reads the tool list and not the README, the descriptions of `get_chat_history` and `search_messages` SHALL name `reply_to`, both its types and their fields of a message, say that the ids can be left out, and say that answers from the local cache do not have it; those of `get_chats`, `search_chats` and `get_chat` SHALL name `reply_to`, and those of `get_chats` and `search_chats`, which the local cache can answer, SHALL say the same about its answers; and the description of the `format` parameter SHALL show the four forms of the reply mark of "`get_chat_history` line format" and say that a `>` after the space is part of the message.

#### Scenario: A reply in the message JSON

- **WHEN** a message that replies to another message or to a story is returned
- **THEN** its message object says to which one, and with which quote

##### Example: what each reply carries

| TDLib's `reply_to` | `reply_to` of the message object |
| --- | --- |
| none | absent |
| message 5242880 of chat 777, no quote | `{"type":"message","message_id":5242880,"chat_id":777}` |
| message 5242880 of chat 777, quote "these two" | `{"type":"message","message_id":5242880,"chat_id":777,"quote":"these two"}` |
| message 5242880 of chat 777, an empty quote | `{"type":"message","message_id":5242880,"chat_id":777}` |
| message 0 of chat 0, quote "from elsewhere" | `{"type":"message","quote":"from elsewhere"}` |
| message 0 of chat 777, or message 5242880 of chat 0, no quote | `{"type":"message"}` |
| story 7 of chat 1001 | `{"type":"story","story_id":7,"story_poster_chat_id":1001}` |

##### Example: a reply decoded from TDLib's own JSON

- **GIVEN** two text messages of chat 777 as TDLib sends them: message 6291456 with a `reply_to` of type `messageReplyToMessage` for message 5242880 of chat 777, and message 7340032 with `reply_to` null
- **WHEN** their message objects are made
- **THEN** the first has `reply_to` `{"type":"message","message_id":5242880,"chat_id":777}`, the second has no `reply_to`, and both keep `id`, `chat_id`, `date`, `sender`, `is_outgoing`, `type` and `text`

#### Scenario: A reply in every output that reads

- **WHEN** a tool or a command that reads messages or chats answers through TDLib with a message that is a reply
- **THEN** the message object has `reply_to`

##### Example: outputs that keep the reply

| Output | Library method | Where the reply stands |
| --- | --- | --- |
| `get_chat_history`, `telegram-all history` | `getChatHistory` | the message |
| `search_messages`, `telegram-all search` | `searchMessages` | the message |
| `get_chats`, `telegram-all chats` | `getChats` | `last_message` |
| `search_chats` | `searchChats` | `last_message` |
| `get_chat` | `getChat` | `last_message` |

#### Scenario: A reply in the answer of a change

- **WHEN** a tool that sends, edits, forwards or creates answers with a message that is a reply
- **THEN** its message object has no `reply_to`

##### Example: no reply_to after a change

- **GIVEN** a text message that replies to message 5242880 of chat 777 and quotes "these two"
- **WHEN** its object is made for `get_chat_history`, and for `send_message`, `edit_message`, `forward_messages` or `create_group`
- **THEN** the first has `reply_to` with the quote, and the others have no `reply_to`

#### Scenario: A reply in the local cache

- **WHEN** the message is answered from the local cache
- **THEN** its message object has no `reply_to`

##### Example: a cached reply

- **GIVEN** two cached text messages that are replies: one whose record has TDLib's flag for reply data and those data after its content, and one of the older form, with the id of the message replied to before its content
- **WHEN** the reader makes their message objects
- **THEN** each object has its `text` and no `reply_to`

#### Scenario: Tool list names the reply

- **WHEN** an MCP client lists the tools
- **THEN** it can learn of `reply_to` and of the mark without the README

##### Example: both reading tools describe reply_to

- **GIVEN** the server's tool list
- **WHEN** the descriptions of `get_chat_history` and `search_messages`, and of the parameter `format`, are read
- **THEN** each tool's description contains `reply_to`, `message_id`, `chat_id`, `quote` and `story` and says that local-cache answers do not have it; those of `get_chats`, `search_chats` and `get_chat` contain `reply_to`, the first two with the same sentence on local-cache answers; and that of `format` contains `in>123`, `in>chat/123`, `in>?` and `in>story` and says that a `>` after the space is part of the message
