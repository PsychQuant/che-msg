# telegram-all-cli Specification

## Purpose

Defines the `telegram-all` command-line tool: a way to use the personal Telegram account from a terminal through `TelegramAllLib`, without the MCP server or the MCP SDK.

## Requirements

### Requirement: CLI executable for personal Telegram operations

The system SHALL provide a `telegram-all` CLI executable that exposes core Telegram personal account operations via ArgumentParser subcommands. The CLI SHALL depend on `TelegramAllLib` and `swift-argument-parser`, and SHALL NOT depend on the MCP SDK.

#### Scenario: CLI displays help

- **WHEN** user runs `telegram-all --help`
- **THEN** the CLI SHALL display available subcommands and usage information

#### Scenario: CLI reads environment variables for authentication

- **WHEN** `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` environment variables are set
- **THEN** the CLI SHALL use them to initialize the TDLib client
- **WHEN** the environment variables are not set
- **THEN** the CLI SHALL exit with an error message indicating the missing variables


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
### Requirement: CLI subcommands cover core read and write operations

The CLI SHALL provide subcommands for the following operations:

- `me` — display current user info
- `chats` — list recent conversations
- `history <chat_id>` — read message history from a chat
- `search <chat_id> <query>` — search messages within a chat
- `send <chat_id> <text>` — send a text message
- `contacts` — list contacts

#### Scenario: List recent chats

- **WHEN** user runs `telegram-all chats`
- **THEN** the CLI SHALL output a JSON array of recent conversations with id, title, type, and unread_count

#### Scenario: Read chat history

- **WHEN** user runs `telegram-all history <chat_id>`
- **THEN** the CLI SHALL output a JSON array of messages with id, date, sender, type, and text content

#### Scenario: Send a message

- **WHEN** user runs `telegram-all send <chat_id> <text>`
- **THEN** the CLI SHALL send the message via the authenticated personal account
- **AND** output the sent message as JSON

#### Scenario: Search messages

- **WHEN** user runs `telegram-all search <chat_id> <query>`
- **THEN** the CLI SHALL output matching messages as a JSON array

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
### Requirement: CLI send attaches files

`telegram-all send` SHALL accept a repeatable `--file <path>` option. With one or more `--file`, the command SHALL send those files from the user's own account under the rules of the `telegram-file-sending` capability (path checks, groups of at most ten, caption on the first file, waiting for results) and print the same JSON report as the MCP tools; the text argument SHALL become optional and, when given, SHALL be the caption. `--photo` SHALL send the files as `send_photo` does; without it they SHALL be sent as `send_document` does. `--no-compress` SHALL be accepted only with `--photo` and SHALL send the images as files. `--timeout <seconds>` SHALL set the wait, 1 to 1800; when it is omitted the wait SHALL be 300 seconds with `--file` and 60 seconds without. Without `--file`, the text argument SHALL stay required and the command SHALL send a text message and wait for its send result as `send_message` does: it SHALL print the message JSON with `status` when the message is sent or unconfirmed, and SHALL exit with a non-zero status and TDLib's error when the send fails or the message is deleted before it is sent. An unconfirmed result SHALL say that the command has exited, that the message may not have been sent, and that the chat is to be checked before sending again.

#### Scenario: Send two files with a caption

- **WHEN** user runs `telegram-all send <chat_id> "報告" --file /tmp/a.pdf --file /tmp/b.pdf`
- **THEN** the CLI SHALL send both files as documents with "報告" on the first, and print the per-file JSON report

##### Example: send parses repeated file options

| Arguments | Parsed |
| --------- | ------ |
| `42 報告 --file /tmp/a.pdf --file /tmp/b.pdf` | chat 42, caption "報告", files `[/tmp/a.pdf, /tmp/b.pdf]`, as documents |
| `42 --file /tmp/p.png --photo --no-compress` | chat 42, no caption, files `[/tmp/p.png]`, as photos, compress false |
| `42 hello` | chat 42, text "hello", no files (text message) |

#### Scenario: Text is required without files

- **WHEN** user runs `telegram-all send <chat_id>` with neither text nor `--file`
- **THEN** the CLI SHALL fail with a usage error and send nothing

##### Example: send without text or files is a usage error

| Arguments | Result |
| --------- | ------ |
| `42` | usage error, nothing sent |
| `42 --file /tmp/a.pdf --no-compress` | usage error (`--no-compress` needs `--photo`), nothing sent |

#### Scenario: The wait depends on whether files are sent

- **WHEN** user runs `telegram-all send` without `--timeout`
- **THEN** the CLI SHALL wait at most 60 seconds for a text message and at most 300 seconds for files

##### Example: send resolves the default timeout

| Arguments | Wait |
| --------- | ---- |
| `42 hello` | 60 |
| `42 --file /tmp/a.pdf` | 300 |
| `42 hello --timeout 5` | 5 |
| `42 --file /tmp/a.pdf --timeout 900` | 900 |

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
