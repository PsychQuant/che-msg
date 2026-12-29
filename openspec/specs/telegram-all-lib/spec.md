# telegram-all-lib Specification

## Purpose

Defines `TelegramAllLib`, the TDLib wrapper that the MCP server and the `telegram-all` CLI share, and the dependency boundary that keeps it free of the MCP SDK.

## Requirements

### Requirement: Standalone TDLib wrapper library

The system SHALL provide a `TelegramAllLib` Swift package target that wraps TDLib functionality without any MCP SDK dependency. The library SHALL expose the `TDLibClient` public methods (authentication, chat operations, message operations, contact/user operations, group management, read state, logout) and SHALL depend only on Foundation, TDLibKit, TDLibFramework and the package's own `CTDLibSQLite` C target, which the local TDLib cache reader uses.

#### Scenario: MCP server imports TelegramAllLib

- **WHEN** the `CheTelegramAllMCPCore` target is built
- **THEN** it SHALL successfully import `TelegramAllLib` and access all `TDLibClient` public methods

#### Scenario: CLI imports TelegramAllLib without MCP dependency

- **WHEN** the `telegram-all` CLI target is built
- **THEN** it SHALL compile without the MCP SDK in its dependency graph
- **AND** it SHALL access all `TDLibClient` public methods

<!-- @trace
source: refactor-telegram-all-mcp
updated: 2026-10-25
code:
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientDateFilterTests.swift
  - .spectra.yaml
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/che-archive-lines/test-plugin-layout-mutations.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - che-telegram-all-mcp/mcpb/PRIVACY.md
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - .agents/skills/spectra-propose/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibSyncStateTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveDayFile.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - tests/frontmatter-subset-fuzz/compare.py
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownSenderResolveTests.swift
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - plugins/che-telegram-mcp/hooks/check-mcp.sh
  - .agents/skills/spectra-commit/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - AGENTS.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthStatusNextStepTests.swift
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthRunHandlerTests.swift
  - README.md
  - plugins/che-archive-lines/skills/archive-lines/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/LogoutFlowTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - che-telegram-all-mcp/Tests/E2ETests/TelegramE2ETests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AutoFireChainTests.swift
  - che-telegram-bot-mcp/mcpb/manifest.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ArchiveToolArgs.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/AuthCoalescing.swift
  - che-telegram-all-mcp/run.sh
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LogoutFlow.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalCacheArchiveTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ErrorResponses.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONDecoderRegressionTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveTDLibErrorTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibSyncState.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientTests.swift
  - plugins/che-archive-lines/scripts/line-save-chat.sh
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthStateLockingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibSessionReset.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - plugins/che-telegram-mcp/skills/send/SKILL.md
  - che-telegram-bot-mcp/README.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthCoalescingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibSyncWaitTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientPaginationTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/DateParsing.swift
  - tests/frontmatter-subset-fuzz/bun_parse.js
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LogoutResetTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveMediaTests.swift
  - plugins/che-telegram-mcp/skills/auth/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MessageFilters.swift
  - che-msg.code-workspace
  - plugins/che-telegram-mcp/skills/search/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SyncNoteTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveMedia.swift
  - .claude-plugin/marketplace.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/AuthErrorResponseTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/SyncNote.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/AuthResponses.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - tests/che-archive-lines/test-plugin-layout.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - tests/lib/install_refs.py
  - tests/lib/wrapper_harness.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - plugins/che-archive-lines/.claude-plugin/plugin.json
  - che-telegram-bot-mcp/run.sh
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - .agents/skills/spectra-verify/SKILL.md
  - plugins/che-telegram-mcp/README.md
  - tests/frontmatter-subset-fuzz/run.sh
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MessageMediaFileTests.swift
  - plugins/che-archive-lines/CHANGELOG.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - che-telegram-all-mcp/Package.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/ChatArchiverTests.swift
  - che-telegram-bot-mcp/CHANGELOG.md
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/TDLibClient.swift
  - tests/lib/frontmatter_subset.py
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - plugins/che-telegram-mcp/hooks/hooks.json
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/DateParsingTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - tests/che-archive-lines/test-config-validation.sh
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibClientBackwardCompatTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveDayFileTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibAuthErrorTests.swift
  - che-telegram-all-mcp/Sources/telegram-all/AuthHelper.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+Archive.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/HandlerGlueTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerHandlerLogicTests.swift
  - plugins/che-telegram-mcp/.mcp.json
  - plugins/che-telegram-mcp/skills/archive-telegram/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ArchiveToolTests.swift
  - che-telegram-all-mcp/Tests/E2ETests/DumpChatToMarkdownE2ETests.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift
  - tests/che-telegram-mcp/test-plugin-layout.sh
  - tests/frontmatter-subset-fuzz/gen.py
  - che-telegram-all-mcp/mcpb/che-telegram-all-mcp.mcpb
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownFormatTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-bot-mcp/mcpb/PRIVACY.md
  - che-telegram-all-mcp/CHANGELOG.md
  - plugins/che-telegram-mcp/skills/chats/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - plugins/che-archive-lines/README.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
-->

---
### Requirement: A chat TDLib has not loaded is loaded by its id

Before its first request on a chat, every `TDLibClient` method that takes a chat id SHALL make that chat known to TDLib: `getChat`, `getChatHistory`, `searchMessages`, `sendMessage`, `editMessage`, `deleteMessages`, `forwardMessages` (the source chat and the destination chat), `getChatMembers`, `pinMessage`, `unpinMessage`, `setChatTitle`, `setChatDescription`, `addChatMember`, `markAsRead`, and the archive's history source (on every page, whatever the cursor) and single-message read. The call SHALL be made unconditionally, on a line of its own, before the method's first request. The MCP tools and CLI commands built on these methods, including `dump_chat_to_markdown`, `archive_chat_to_markdown` and `download_message_media`, inherit this. Making a chat known SHALL send `getChat`; when `getChat` fails with code 400, the client SHALL create the chat from its id by TDLib's id ranges: `createPrivateChat` for a user id (1 to 2^40 − 1), `createBasicGroupChat` for a basic group id (−1 to −999 999 999 999), and `createSupergroupChat` for a supergroup or channel id (−1 000 000 000 001 to −1 997 852 516 352), each with `force: false`. Creating a chat changes only TDLib's local state: it sends no message and changes nothing in the chat, also when it runs before a write request.

The outcome of making a chat known SHALL follow TDLib's answers, as listed here (PsychQuant/che-msg#71); TDLib answers `getChat` for a chat it has not loaded with `Error{code: 400, message: "Chat not found"}`, and a create request with `Error{code: 400, message: "Chat info not found"}` when it has no information about the user or group and `Error{code: 400, message: "Can't access the chat"}` when it has some but the account cannot read the chat:

- When `getChat` fails with an error other than code 400 (for example a rate limit, or a closed session), the method SHALL throw that error unchanged and SHALL NOT send a create request.
- When `getChat` fails with code 400 and the chat id is in none of the ranges above (for example a secret chat id: this client opens TDLib with secret chats off), the method SHALL throw that `getChat` error unchanged, without a hint, and SHALL NOT send a create request.
- When the create request fails with code 400 and the message `Chat info not found`, the method SHALL throw `TDError.unknownChat(chatId:code:message:)` carrying the code and message of the `getChat` error, not those of the create request. The MCP server SHALL report it as a JSON content block `{"type": "tdlib_error", "code": <code>, "message": <message>, "hint": <string>}` with `isError: true`, where the hint names the chat id, says that TDLib has no information about the chat and could not load it by its id, tells the caller to call `get_chats` with a limit large enough to reach the chat and then try again, and says that `get_chats` reads only the main chat list, so it does not load a chat archived in Telegram; the `telegram-all` CLI SHALL print the code, the message and the same hint.
- When the create request fails in any other way (for example `Can't access the chat`, another code 400 message, a rate limit, or a closed session), the method SHALL throw that error unchanged, without a hint.

#### Scenario: a known chat is used as it is

- **WHEN** `get_chat_history` is called with a chat id and `getChat` succeeds
- **THEN** no create request is sent and the history is read

#### Scenario: an unseen one-to-one chat is created from its id

- **WHEN** `get_chat_history` is called with the chat id of a user that TDLib has not loaded, and `getChat` answers `Error{code: 400, message: "Chat not found"}`
- **THEN** the client sends `createPrivateChat(force: false, userId: <that id>)` and, when it succeeds, reads the history

#### Scenario: a chat TDLib has no information about is reported with TDLib's original error and a hint

- **WHEN** `getChat` answers `Error{code: 400, message: "Chat not found"}` for a supergroup chat id and `createSupergroupChat` answers `Error{code: 400, message: "Chat info not found"}`
- **THEN** the MCP response is `{"type": "tdlib_error", "code": 400, "message": "Chat not found", "hint": <string>}` with `isError == true`, and the hint names the chat id and `get_chats` and says that `get_chats` does not load a chat archived in Telegram

#### Scenario: a chat the account cannot access keeps the create request's error

- **WHEN** `getChat` answers code 400 for a supergroup chat id and `createSupergroupChat` answers `Error{code: 400, message: "Can't access the chat"}` (for example a private supergroup the account has left)
- **THEN** the MCP response is `{"type": "tdlib_error", "code": 400, "message": "Can't access the chat"}` with `isError == true` and no `hint`

#### Scenario: an id no chat can be created from

- **WHEN** `getChat` answers `Error{code: 400, message: "Chat not found"}` for a secret chat id
- **THEN** no create request is sent and the client throws `TDError.tdlibError(code: 400, message: "Chat not found")`, which the server reports without a `hint`

#### Scenario: a rate limit while creating the chat stays a rate limit

- **WHEN** `getChat` answers code 400 and `createPrivateChat` answers `Error{code: 429, message: "Too Many Requests: retry after 30"}`
- **THEN** the client throws `TDError.tdlibError(code: 429, message: "Too Many Requests: retry after 30")`, so the archive can wait it out

#### Scenario: an archive page below a cursor makes the chat known too

- **WHEN** the archive's history source is asked for `page(chatId: 123456789, fromMessageId: 5000, limit: 100)` and TDLib has not loaded chat 123456789
- **THEN** the client sends `getChat(chatId: 123456789)` (and, on its 400, `createPrivateChat(force: false, userId: 123456789)`) before it sends `getChatHistory`, as it does for the first page

#### Scenario: a write tool makes the chat known first

- **WHEN** `send_message` is called with the chat id of a user that TDLib has not loaded, and `createPrivateChat` succeeds
- **THEN** the message is sent to that chat, and nothing else is sent to it

##### Example: what each id is created as, and what a failure reports

| Chat id | Create request | Create answers | Thrown |
| ------- | -------------- | -------------- | ------ |
| `123456789` | `createPrivateChat(force: false, userId: 123456789)` | the chat | (the chat is used) |
| `-123456789` | `createBasicGroupChat(basicGroupId: 123456789, force: false)` | `400 "Chat info not found"` | `unknownChat` with the `getChat` error |
| `-1001234567890` | `createSupergroupChat(force: false, supergroupId: 1234567890)` | `400 "Can't access the chat"` | `tdlibError(400, "Can't access the chat")` |
| `-1001234567890` | `createSupergroupChat(force: false, supergroupId: 1234567890)` | `429 "Too Many Requests: retry after 30"` | that error |
| `-1997852516353` (secret chat range) | none | — | the `getChat` error |
| `0` | none | — | the `getChat` error |

---
### Requirement: send_message answers after the send result

After TDLib creates a text message, `send_message` SHALL answer only once the message's send result is known or `timeout_seconds` (an integer from 1 to 1800, default 60) has passed. A message TDLib returns without a sending state SHALL count as sent; a message in the pending state SHALL take its result from `updateMessageSendSucceeded`, `updateMessageSendFailed` or `updateDeleteMessages` (with `from_cache` false), matched by chat id and temporary id. The answer SHALL be the message object the tool returned before this change, with these differences:

- sent: `id` SHALL be the new message id from TDLib and `status` SHALL be `sent`;
- failed: the tool SHALL return an error result carrying TDLib's error code and message, and the message SHALL be empty when the code is 406;
- deleted before it was sent: the tool SHALL return an error result saying the message was deleted before it was sent;
- no result within `timeout_seconds`: `status` SHALL be `unconfirmed`, `id` SHALL stay the temporary id, and `note` SHALL say that the message may already have been sent, that its id will change, and that the chat is to be checked before sending again or editing. An unconfirmed message SHALL NOT be reported as an error, and nothing SHALL be cancelled.

When the call is cancelled, `send_message` and `forward_messages` SHALL wait no longer for a result; the message is still sent.

A `timeout_seconds` that is not an integer from 1 to 1800 SHALL be rejected before anything is sent.

#### Scenario: A pending text message is answered with its new id

- **WHEN** TDLib returns a pending message with temporary id 101 and later reports `updateMessageSendSucceeded` with new id 5001
- **THEN** `send_message` SHALL answer with `id` 5001 and `status` `sent`

##### Example: Text send outcomes become answers

| Outcome for temporary id 101 | Answer |
| ---------------------------- | ------ |
| `sent(5001)` | message object, `id` 5001, `status` "sent" |
| `failed(400, "PEER_ID_INVALID")` | error, code 400, message "PEER_ID_INVALID" |
| `deleted` | error, message says it was deleted before it was sent |
| `unconfirmed` | message object, `id` 101, `status` "unconfirmed", `note` present |

#### Scenario: Settling a group of messages

- **WHEN** one message comes back with no sending state, one is pending and gets a success update, and one is pending with no update before the timeout
- **THEN** their outcomes SHALL be `sent` with its own id, `sent` with the new id, and `unconfirmed`

##### Example: Settle mixes immediate, awaited and timed-out results

- **GIVEN** messages 201 (no sending state), 202 (pending) and 203 (pending), and a waiter that receives `sent(6002)` for 202
- **WHEN** they are settled with a timeout of 1 second
- **THEN** the outcomes are `201 → sent(201)`, `202 → sent(6002)`, `203 → unconfirmed`

#### Scenario: timeout_seconds is checked before sending

- **WHEN** `send_message` or `forward_messages` is called with `timeout_seconds` outside 1 to 1800
- **THEN** the tool SHALL return an argument error and send nothing

##### Example: Send timeout arguments

| `timeout_seconds` | Result |
| ----------------- | ------ |
| absent | 60 |
| 60 | 60 |
| 1800 | 1800 |
| 0 | rejected |
| 1801 | rejected |
| "ten" | rejected |


<!-- @trace
source: idd-130-send-result-wait
updated: 2026-12-22
code:
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibRequests.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SendResultToolsTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllCLITests/SendCommandTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/RawAnswerTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFailure406Tests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/SendSettleTests.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - plugins/che-telegram-mcp/README.md
  - plugins/che-telegram-mcp/skills/send/SKILL.md
  - plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
-->

#### Scenario: A cancelled call stops waiting for the result

- **WHEN** a call that sends a text or forwards messages is cancelled before the send result is known
- **THEN** it ends at once, and the messages without a result count as `unconfirmed`

##### Example: cancelled while it waits and before

- **GIVEN** a pending message 301 without a result, and a timeout of 10 seconds
- **WHEN** the call is cancelled while it waits, and in a second run before it begins to wait
- **THEN** each time it ends before the timeout with `unconfirmed`

---
### Requirement: forward_messages reports each message's result

`forward_messages` SHALL return an array with one entry per id in `message_ids`, in the same order. `message_ids` SHALL be a list of one or more integers, each a number or its decimal text; when any item is something else, the tool SHALL return an argument error that names the item and SHALL forward nothing. Each entry SHALL carry `source_message_id` and `status` (`sent`, `failed`, `deleted` or `unconfirmed`), decided as `send_message` decides them, with `timeout_seconds` (1 to 1800, default 60) bounding the wait for all entries together; a pending message's result SHALL be matched by the chat id and temporary id in TDLib's answer. Only a `sent` entry SHALL carry the forwarded message's fields, when they can be read, and it SHALL always carry the new id; a `failed` entry SHALL carry `error` with TDLib's code and message (empty for code 406); an entry that is `unconfirmed` because no result arrived in time SHALL carry the temporary id and the same `note` as `send_message`. A message TDLib returns as `null` SHALL be reported `failed` with a message saying it could not be forwarded, and nothing else SHALL be reported that way: when TDLib has accepted the request but its answer for a message cannot be read, the message SHALL be reported `unconfirmed` without an id, with a `note` saying that the answer could not be read, that the message may have been forwarded, and that the chat is to be checked before forwarding again. An answer to an accepted request that departs from the format TDLib documents in one of these four ways SHALL count as unreadable: (1) it has no list, or a list without one item per id in `message_ids`, which makes it unreadable for every message; (2) an item other than `null` has no id or no chat id; (3) the answer has no type or names a type other than `messages`, or an item names a type other than `message` (an item without a type counts as a message); (4) a failed sending state has no error, or an error without a code or a message. A failed sending state SHALL otherwise be reported `failed` with the code and message TDLib gave, and any other sending state, with a known type, an unknown one or none, SHALL be waited for like a pending one whatever its other fields hold. A returned message whose full fields do not decode SHALL still be reported from its id, chat id and sending state. Once TDLib has accepted the request, the tool SHALL NOT return an error result, also when some entries failed; when TDLib refuses the request, the tool SHALL return TDLib's error, and an answer of type `error` SHALL count as a refusal also when its code or message cannot be read; without a readable code the error SHALL carry code 0 and an empty message, because the code may be 406. TDLib is not known to give an answer that departs from its format in a way this requirement and its Examples do not name, such as a type that is `null`, a sending state that is a number, or an error code beyond 32 bits. For such an answer the tool SHALL still return an error result when TDLib refuses the request, and for an accepted request one entry per id in `message_ids`, in order, and no error result; what that error or the entries it affects say is not specified. The one error result that MAY follow an accepted request is the one of the requirement "Values that are not valid JSON are reported as errors"; no answer of TDLib is known to lead to it.

#### Scenario: One message cannot be forwarded

- **WHEN** three messages are forwarded and TDLib returns the second as `null`
- **THEN** the tool SHALL report the first and third from their own results and the second as `failed`, and the call SHALL NOT be an error

##### Example: Forward result with a null entry is read per message

- **GIVEN** `message_ids` `[11, 12, 13]` and TDLib's answer `{"@type":"messages","total_count":3,"messages":[{"id":301,"chat_id":42,...}, null, {"id":303,"chat_id":42,"sending_state":{"@type":"messageSendingStatePending"},...}]}`
- **WHEN** the answer is read
- **THEN** the entries are `11 → message 301, sent`, `12 → cannot be forwarded`, `13 → message 303, pending`

##### Example: Forwarded entry without decodable fields keeps its result

- **GIVEN** an answer whose only message has `"id":304,"chat_id":42` and a `content` of an unknown type
- **WHEN** the answer is read
- **THEN** the entry is `message 304, sent` without message fields

##### Example: Forward report keeps the input order

| Source id | Outcome | Entry |
| --------- | ------- | ----- |
| 11 | `sent(7001)` | `source_message_id` 11, `status` "sent", `id` 7001 |
| 12 | cannot be forwarded | `source_message_id` 12, `status` "failed", `error` message says it could not be forwarded |
| 13 | `unconfirmed` | `source_message_id` 13, `status` "unconfirmed", `id` 303, `note` present |

#### Scenario: TDLib accepted the forward but its answer cannot be read

- **WHEN** TDLib accepts the request and its answer has no message list, a list of another length, or an item that is neither `null` nor a readable message
- **THEN** the tool SHALL return one entry per id in `message_ids`, report the messages it cannot read as `unconfirmed`, and SHALL NOT return an error or say they could not be forwarded

##### Example: Unreadable forward answers are unconfirmed

- **GIVEN** `message_ids` `[11, 12]`

| `messages` in TDLib's answer | Entry for 11 | Entry for 12 |
| ---------------------------- | ------------ | ------------ |
| `null` | unconfirmed, no `id` | unconfirmed, no `id` |
| `[{"id":301,"chat_id":42}]` | unconfirmed, no `id` | unconfirmed, no `id` |
| `[{"id":301,"chat_id":42}, 7]` | sent, `id` 301 | unconfirmed, no `id` |
| `[{"id":301,"chat_id":42}, {"chat_id":42}]` | sent, `id` 301 | unconfirmed, no `id` |
| `[null, {"id":302,"chat_id":42}]` | failed, could not be forwarded | sent, `id` 302 |

#### Scenario: A sending state has fields that cannot be read

- **WHEN** a forwarded message comes back with a sending state of an unknown type, or a failed state without TDLib's error
- **THEN** the unknown state SHALL be waited for, and the failed state SHALL be reported `unconfirmed` as an answer that cannot be read

##### Example: The type of a sending state decides how it is read

- **GIVEN** a forwarded message with temporary id 306, and `updateMessageSendSucceeded` for it with new id 7006 where the message is waited for

| `sending_state` in TDLib's answer | Entry |
| --------------------------------- | ----- |
| `{"@type":"messageSendingStateFuture","error":"x"}` | sent, `id` 7006 |
| `{}` | sent, `id` 7006 |
| `{"@type":"messageSendingStateFailed","error":{"code":400,"message":"PEER_ID_INVALID"}}` | failed, "PEER_ID_INVALID" |
| `{"@type":"messageSendingStateFailed"}` | unconfirmed, no `id` |

#### Scenario: TDLib refuses the request with an error that cannot be read in full

- **WHEN** TDLib answers the request with an object of type `error`
- **THEN** the tool SHALL return an error result with the fields that can be read

##### Example: An error answer is a refusal whatever its fields hold

| TDLib's answer | Error |
| -------------- | ----- |
| `{"@type":"error","code":400,"message":7}` | code 400, empty message |
| `{"@type":"error","code":true,"message":"SECRET_REASON"}` | code 0, empty message |
| `{"@type":"error","code":"406","message":"SECRET_REASON"}` | code 0, empty message |
| `{"@type":"error"}` | code 0, empty message |

#### Scenario: An object in the answer has another type

- **WHEN** TDLib's answer, or an item of its list, is an object of another type than the expected one
- **THEN** the messages it stands for SHALL be reported `unconfirmed` as an answer that cannot be read

##### Example: An object of another type is not read

- **GIVEN** `message_ids` `[11]`

| TDLib's answer | Entry for 11 |
| -------------- | ------------ |
| `{"@type":"ok","messages":[null]}` | unconfirmed, no `id` |
| `{"@type":"messages","messages":[{"@type":"chat","id":301,"chat_id":42}]}` | unconfirmed, no `id` |
| `{"@type":"messages","messages":[{"@type":"message","id":301,"chat_id":42}]}` | sent, `id` 301 |

#### Scenario: An answer departs from TDLib's format in a way that is not named

- **WHEN** TDLib accepts the request and an item of its answer holds a value TDLib does not document, other than those named above
- **THEN** the tool SHALL return one entry per id in `message_ids`, in order, and SHALL NOT return an error result

##### Example: An answer outside the documented format still has one entry per id

- **GIVEN** `message_ids` `[11, 12]`

| `messages` in TDLib's answer | Entry for 11 | Entry for 12 |
| ---------------------------- | ------------ | ------------ |
| `[{"@type":null,"id":301,"chat_id":42}, null]` | any `status` | failed, could not be forwarded |
| `[{"id":301,"chat_id":42,"sending_state":7}, null]` | any `status` | failed, could not be forwarded |
| `[{"id":301,"chat_id":42,"sending_state":{"@type":"messageSendingStateFailed","error":{"code":4000000000,"message":"X"}}}, null]` | any `status` | failed, could not be forwarded |

#### Scenario: message_ids is checked before forwarding

- **WHEN** `forward_messages` is called with `message_ids` that holds an item which is not an integer
- **THEN** the tool SHALL return an argument error and forward nothing

##### Example: Forward ids are read or refused as a whole

| `message_ids` | Result |
| ------------- | ------ |
| `[11, "12", 13]` | 11, 12 and 13 are forwarded |
| `[11, "12x", 13]` | error naming `message_ids[1]` |
| `[11, null]` | error naming `message_ids[1]` |
| `[1.5]` | error naming `message_ids[0]` |
| `[]` | error naming `message_ids` |
| absent | error naming `message_ids` |

---
### Requirement: Values that are not valid JSON are reported as errors

Before it writes a value as JSON, the package SHALL check that the value is one JSON can hold. When the answer of a tool or of a `TelegramAllLib` method holds a number that is not finite, or a type JSON has no form for, writing it SHALL throw an error that the caller can catch, and the process SHALL keep running. The answer SHALL NOT be replaced by an empty object or an empty list, because a reader takes that for "no messages". Two kinds of answer hold only text, integers, booleans and null, and are not covered: the summaries of a dump and of an archive, and the fixed answers of the authentication tools, of `logout` and of errors. For a method that has already changed something on Telegram (`sendMessage`, `editMessage`, `forwardMessages`, `createGroup`), the error SHALL say that TDLib carried out the call and that repeating it repeats its effect.

#### Scenario: Answer that JSON cannot hold

- **WHEN** an answer holds a value that is not valid JSON
- **THEN** writing it throws an error that says the answer cannot be shown
- **AND** a later answer that is valid JSON is written as usual

##### Example: values JSON cannot hold

| Answer | Result |
| ------ | ------ |
| `[{"latitude": NaN}]` | the error `The answer has a value JSON cannot hold (a number that is not finite, or an unsupported type) and cannot be shown.` |
| `{"latitude": infinity}` | the same error |
| `{"date": Date()}` | the same error |
| `[{"id": 5, "text": "嗨", "media": null}]` | `[{"id":5,"media":null,"text":"嗨"}]` |

#### Scenario: Answer of a call that changed something

- **WHEN** the answer of `sendMessage`, `editMessage`, `forwardMessages` or `createGroup` holds a value that is not valid JSON
- **THEN** the error says that TDLib carried out the call

##### Example: a sent message whose answer holds NaN

- **GIVEN** TDLib created the message, and its answer is `{"latitude": NaN}`
- **WHEN** the answer is written as text
- **THEN** the error is `TDLib carried out the call, but its answer has a value JSON cannot hold and cannot be shown. Repeating the call repeats its effect.`

---
### Requirement: A list of ids is read or refused as a whole

`message_ids` of `delete_messages` and `mark_as_read`, and `user_ids` of `create_group`, SHALL be a list of one or more integers, each a number or its decimal text. When any item is something else, the tool SHALL return an argument error that names the item by its position, counted from 0, and SHALL send no request for the call. When the argument is absent, null, empty or not a list, the error SHALL name the argument. `create_group` without a `title` SHALL return an error that names `title`. The same reading applies to `message_ids` of `forward_messages`, whose own requirement states it.

#### Scenario: One item is not an integer

- **WHEN** `delete_messages`, `mark_as_read` or `create_group` is called with a list that holds an item which is not an integer
- **THEN** the tool returns an argument error that names the item, and no message is deleted or marked as read and no group is created

##### Example: id lists

| List | Result |
| ---- | ------ |
| `[11, "12", 13.0]` | 11, 12, 13 |
| `[11, "12x", 13]` | error naming item 1 and quoting `12x` |
| `[11, null]` | error naming item 1 |
| `[1.5]` | error naming item 0 |
| `[true]` | error naming item 0 |
| `[]` | error naming the argument |
| `"11"` | error naming the argument and saying that it must be a list of integers |
| null | error naming the argument |
| absent | error naming the argument |

---
### Requirement: create_group reports a group it could not read back

`TDLibClient.createGroup` creates the group with one request and reads the new chat with a second one. When the first request succeeded and the second one fails for any reason, including a session that is closing, `createGroup` and the `create_group` tool SHALL answer with a success, not with an error: an object with the fields `id`, the chat id TDLib gave the new group, and `note`, with `not_added` when TDLib lists users that were not added ("Users that were not added to a group are reported"), and with no other field. The `note` SHALL say that the group was created and that it is not to be created again, and SHALL end with the description of the error of the second request. The answer SHALL NOT hold a title or any other detail of the chat, because none was read. When the second request succeeds the answer is the chat, without a `note`. When the first request fails, the call fails with its error.

#### Scenario: Reading the new group back fails

- **WHEN** TDLib created the group and the request that reads it back fails
- **THEN** the answer is a success with the chat id of the group and a `note`

##### Example: read-back results

- **GIVEN** TDLib created the group with chat id -5012

| Second request | Answer |
| -------------- | ------ |
| succeeds with `{"id": -5012, "title": "Trip"}` | `{"id":-5012,"title":"Trip"}` |
| `tdlibError(code: 500, message: "Request aborted")` | `id` -5012 and the `note` `The group was created, and id is its chat id. Do not create it again: that makes a second group. Only reading its details back failed: TDLib error 500: Request aborted` |
| `tdlibError(code: 406, message: "")` | `id` -5012 and a `note` that ends with `failed: TDLib error 406: ` |
| `sessionClosed` | `id` -5012 and a `note` that ends with the description of `sessionClosed` |

---
### Requirement: Users that were not added to a group are reported

TDLib answers a request that adds people to a group with a success and a list of the users that were not added, each with its user id and whether a Telegram Premium subscription would have allowed adding it. The list SHALL reach the caller:

- When the list of an `addChatMember` answer is not empty, `TDLibClient.addChatMember` and the `add_chat_member` tool SHALL fail with an error that names the user id and the chat id, says that the user was not added, and says that a Telegram Premium subscription would have allowed it when TDLib says so and only then. The error SHALL NOT state a reason as certain, because TDLib gives none. When the list is empty the answer is `{"ok": true}`.
- When the list of a new group is not empty, `TDLibClient.createGroup` and the `create_group` tool SHALL still answer with a success, because the group exists, and the answer SHALL hold `not_added`: one object per listed user in TDLib's order, with exactly the fields `user_id` and `premium_would_allow`. This applies to the answer with the chat and to the answer with a `note` alike. When the list is empty the answer SHALL NOT hold `not_added`.

#### Scenario: Adding one user to a group

- **WHEN** `add_chat_member` is called and TDLib answers the request without an error
- **THEN** the tool answers `{"ok": true}` only when TDLib lists nobody as not added, and with an error otherwise

##### Example: answers to adding one user

- **GIVEN** user 1002 is to be added to chat -5012

| TDLib's list of users not added | Result |
| ------------------------------- | ------ |
| empty | `{"ok": true}` |
| 1002, Premium would not allow it | error `User 1002 was not added to chat -5012. Telegram gives no reason; the user's privacy settings may not allow it.` |
| 1002, Premium would allow it | the same error, followed by ` A Telegram Premium subscription would have allowed it.` |

#### Scenario: Creating a group with several users

- **WHEN** `create_group` creates a group and TDLib lists users that were not added
- **THEN** the answer is a success that holds the group and lists these users in `not_added`

##### Example: answers to creating a group

- **GIVEN** TDLib created the group with chat id -5012

| TDLib's list of users not added | Reading the group back | Answer |
| ------------------------------- | ---------------------- | ------ |
| empty | `{"id": -5012, "title": "Trip"}` | `{"id":-5012,"title":"Trip"}` |
| 1003 (Premium would allow it), 1002 (it would not) | `{"id": -5012, "title": "Trip"}` | `{"id":-5012,"not_added":[{"premium_would_allow":true,"user_id":1003},{"premium_would_allow":false,"user_id":1002}],"title":"Trip"}` |
| 1002 (Premium would not allow it) | fails with `tdlibError(code: 500, message: "Request aborted")` | exactly `id` -5012, the `note` of "read-back results" for this error, and `not_added` `[{"premium_would_allow":false,"user_id":1002}]` |
