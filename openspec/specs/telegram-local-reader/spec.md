# telegram-local-reader Specification

## Purpose

Defines the read-only local reader in `TelegramAllLib` that answers chat and message queries directly from TDLib's encrypted on-disk cache while another process holds TDLib. It exists so a session that does not hold TDLib can still read Telegram, without opening a second TDLib instance or writing to TDLib's files.

## Requirements

### Requirement: Reader obtains the SQLite key from the binlog

The local reader SHALL derive the binlog AES-CTR key from TDLib's default key `cucumber` using PBKDF2-SHA256 with the salt recorded in the binlog encryption event and the 2 iterations TDLib uses for a raw key such as `cucumber`, decrypt `td.binlog`, and read the SQLite key from the binlog `sqlite_key` entry. The reader SHALL use only binlog events whose length and CRC are valid and SHALL skip an incomplete event at the end of the file.

#### Scenario: Key extracted from a fixture binlog

- **WHEN** the reader decodes a fixture `td.binlog` created by TDLib 1.8.60 with an empty `databaseEncryptionKey`
- **THEN** it returns the 32-byte `sqlite_key` stored in that binlog

#### Scenario: Truncated last event is skipped

- **WHEN** the fixture `td.binlog` ends with a partially written event
- **THEN** the reader ignores that event and still returns the `sqlite_key` from the complete events

#### Scenario: No sqlite_key in the binlog

- **WHEN** the binlog contains no `sqlite_key` entry
- **THEN** the reader returns `local_reader_unavailable` with reason `key_not_found`


<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Reader never writes TDLib files

The local reader SHALL open `db.sqlite` with `SQLITE_OPEN_READONLY` through the SQLCipher functions bundled in TDLibFramework and SHALL open `td.binlog` read-only. It SHALL NOT modify `db.sqlite`, `db.sqlite-wal` or `td.binlog`, and SHALL NOT create or delete any file in the TDLib database directory. Updates that SQLite itself makes to `db.sqlite-shm`, the shared-memory index it maintains for concurrent readers, are the one exception and SHALL NOT count as the reader writing TDLib files. When `db.sqlite-wal` does not exist, which is the case when no TDLib instance holds the database, the reader SHALL open `db.sqlite` as immutable, so that SQLite creates neither `db.sqlite-wal` nor `db.sqlite-shm`; when `db.sqlite-wal` exists, the reader SHALL read it, so that messages a holder has not yet checkpointed into `db.sqlite` are included.

#### Scenario: Directory unchanged after reading

- **WHEN** the reader answers `get_chat_history` against a copy of a TDLib database directory
- **THEN** every file in that directory other than `db.sqlite-shm` has the same size and modification time as before the call, and no file was added or removed

#### Scenario: Directory unchanged when no TDLib instance holds the database

- **WHEN** the reader reads a copy of a TDLib database directory that contains `td.binlog` and `db.sqlite` but no `db.sqlite-wal`
- **THEN** every file in that directory has the same size and modification time as before, and no file was added, `db.sqlite-wal` and `db.sqlite-shm` included

#### Scenario: Data a holder has not checkpointed is read

- **WHEN** a TDLib instance holding the database has committed a row that is still only in `db.sqlite-wal`, and the reader reads the directory
- **THEN** the reader's result includes that row, and only `db.sqlite-shm` changed


<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Reader reads only a logged-in TDLib directory

The local reader SHALL read a TDLib database directory only when the binlog key-value store, replayed as TDLib replays it (a rewrite replaces the entry with the same event id, an `Empty` rewrite erases it), holds the entry `auth` with the value `ok`, which TDLib writes on login and replaces with `logout` or `destroy` when the session ends. Otherwise the reader SHALL return `local_reader_unavailable` with reason `not_authenticated`.

#### Scenario: Directory that was never logged in

- **WHEN** the reader is pointed at a TDLib directory whose binlog has no `auth` entry
- **THEN** it returns `local_reader_unavailable` with reason `not_authenticated` and reads no chat or message

#### Scenario: Directory that was logged out

- **WHEN** the binlog's latest `auth` entry is `logout`
- **THEN** the reader returns `local_reader_unavailable` with reason `not_authenticated`


<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Reader never exposes the database key

The local reader SHALL NOT log, cache to disk, return, or include in any error message the binlog key or the SQLite key.

#### Scenario: Key absent from outputs

- **WHEN** the reader answers any supported tool or returns any error
- **THEN** neither key's bytes, hex form, nor base64 form appear in the tool result, in stderr, or in any file the reader writes


<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Reader accepts only verified TDLib versions

The local reader SHALL check the TDLib version and the SQLite `user_version` before reading and SHALL proceed only for TDLib 1.8.60 (commit `cb863c16`) and its SQLite `user_version`. For any other version it SHALL return `local_reader_unavailable` with reason `unsupported_tdlib_version` and SHALL NOT return partial results.

#### Scenario: Unknown SQLite user_version

- **WHEN** `db.sqlite` reports a `user_version` that differs from the verified value
- **THEN** the reader returns `{"type":"local_reader_unavailable","reason":"unsupported_tdlib_version","message":...}` with `isError: true`


<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Reader answers five tools with the TDLib-mode JSON fields

The local reader SHALL answer `get_chats`, `search_chats`, `get_chat_history`, `search_messages` and `dump_chat_to_markdown`. Chat objects SHALL use the fields `id`, `title`, `type` and, when the cache holds a message for the chat, `last_message` (the newest cached message; one that cannot be decoded appears as "Undecodable records are reported, not guessed" describes). Message objects SHALL use the fields `id`, `chat_id`, `date`, `sender`, `is_outgoing`, `type`, `text` or `caption` when present, and `content_type` when present. A field the reader cannot determine SHALL be omitted rather than filled with a placeholder value. A message whose decoded internal content type is `Audio` SHALL have `type` `audio`, as in TDLib mode. A message whose `type` is `other` SHALL carry `content_type`, the TDLib API constructor name that TDLib 1.8.60's `get_message_content_object` returns for its internal content type (for example `messageContact` for `Contact`, `messageBasicGroupChatCreate` for `ChatCreate`), when that function returns one constructor for that internal type whatever the payload. For the 12 internal content types where it chooses between constructors, `content_type` SHALL be what the requirement "Names of content types that depend on the stored record" gives, or omitted where that requirement says so. The `type` of a decoded message SHALL follow from its internal content type alone. For a named internal content type that is the `type` TDLib mode gives for most messages of that type, but not for all, because TDLib mode also looks at the payload: for example, it reports a `Text` message that is a single emoji, when the emoji has an animation or is a custom emoji, as `other` (`messageAnimatedEmoji`), and it replaces content it rejects as invalid when it loads the message, such as a `Photo` message whose photo is empty, with `other` (`messageUnsupported`). The reader does not check the payload for either, so it reports those messages as `text` and `photo`. A message whose `type` is not `other` SHALL NOT carry `content_type`. `get_chat_history` SHALL accept the same arguments as in TDLib mode, including its date range filters. `dump_chat_to_markdown` SHALL produce the Markdown format defined by the `telegram-history-export` capability. Message text SHALL come from decoding the message `data`, not from the `text` column. `search_messages` SHALL return the messages whose decoded text contains the query as a case-insensitive substring.

#### Scenario: Search matches decoded text

- **WHEN** `search_messages` is called with query `HELLO` for a chat whose cached messages decode to the texts "hello there" and "bye"
- **THEN** the result contains only the message whose text is "hello there"

#### Scenario: Chat history from the local cache

- **WHEN** `get_chat_history` is called for a private chat whose messages exist in the cache
- **THEN** the first content item is a JSON array of message objects ordered as in TDLib mode, each with `id`, `chat_id`, `date`, `sender`, `is_outgoing`, `type`, and `text` for text messages

##### Example: one text message

- **GIVEN** the cache holds message 5242880 in chat 777 sent by user 1001 at Unix time 1760000000 with text "hello"
- **WHEN** `get_chat_history` is called with `chat_id` 777
- **THEN** the array contains `{"id":5242880,"chat_id":777,"date":1760000000,"sender":{"type":"user","user_id":1001},"is_outgoing":false,"type":"text","text":"hello"}`

#### Scenario: Content type of a message the reader does not map

- **WHEN** the reader decodes a cached message as far as its content, and the internal content type is outside the types the reader maps to a named `type`
- **THEN** its object has `type` `other`, and `content_type` when TDLib names that internal type with one constructor, or when the stored record or the chat tells which of several it is

##### Example: a cached contact carries its content type

- **GIVEN** the cache holds message 5242880 in chat 777 sent by user 1001 at Unix time 1760000000 whose internal content type is 8 (`Contact`)
- **WHEN** `get_chat_history` is called with `chat_id` 777
- **THEN** the array contains `{"id":5242880,"chat_id":777,"date":1760000000,"sender":{"type":"user","user_id":1001},"is_outgoing":false,"type":"other","content_type":"messageContact"}`

##### Example: every internal content type has its type and name

- **GIVEN** a cached message for each internal content type from 0 to 85, whose record ends right after the type except that a `Text` record carries its text
- **WHEN** the reader decodes them
- **THEN** each has the `type` `text` 0, `animation` 1, `audio` 2, `document` 3, `photo` 4, `sticker` 5, `video` 6, `voice_note` 7, `location` 9 and 35, `video_note` 31, `poll` 40, otherwise `other`; among the 74 reported as `other`, the 12 with more than one constructor have no `content_type`, because what decides between them is missing, and the other 62 have the constructor `get_message_content_object` returns for them, and no message with a named `type` has `content_type`

#### Scenario: Audio from the local cache

- **WHEN** the reader decodes a cached message as far as its content, and the internal content type is 2 (`Audio`)
- **THEN** its object has `type` `audio` and no `content_type`

##### Example: a cached audio message

- **GIVEN** the cache holds message 5242880 in chat 777 sent by user 1001 at Unix time 1760000000 whose internal content type is 2 (`Audio`)
- **WHEN** `get_chat_history` is called with `chat_id` 777, and `dump_chat_to_markdown` is called for the same chat
- **THEN** the array contains `{"id":5242880,"chat_id":777,"date":1760000000,"sender":{"type":"user","user_id":1001},"is_outgoing":false,"type":"audio"}`, and the dump writes the message as `[audio]`

#### Scenario: A named type follows the internal content type, not the payload

- **WHEN** the reader decodes a cached text message whose whole text is one emoji
- **THEN** its object has `type` `text`, the emoji as `text`, and no `content_type`, although TDLib mode can report that message as `other` with `content_type` `messageAnimatedEmoji`

##### Example: a one-emoji text stays text

- **GIVEN** a cached message whose internal content type is 0 (`Text`) and whose text is `👍`
- **WHEN** the reader decodes it
- **THEN** its object has `type` `text`, `text` `👍` and no `content_type`

#### Scenario: History pages strictly below from_message_id, like TDLib

- **WHEN** `get_chat_history` is called with a non-zero `from_message_id`, with or without `max_messages`
- **THEN** the result starts at the newest cached message whose id is below `from_message_id`, and does not include the message `from_message_id` itself, as TDLib's `getChatHistory` at offset 0 does

##### Example: paging with the lowest id returned

- **GIVEN** chat 777 holds messages 5242880, 6291456 and 7340032 in the cache
- **WHEN** `get_chat_history` is called with `chat_id` 777, `limit` 1, and `from_message_id` set each time to the lowest id of the previous page (0 at first)
- **THEN** the pages are `[7340032]`, `[6291456]`, `[5242880]`, then `[]`, and no message appears twice

#### Scenario: Unread count omitted

- **WHEN** `get_chats` is answered by the reader and the unread count is not decodable from the cache
- **THEN** chat objects omit `unread_count` instead of reporting 0

---
### Requirement: Reader marks its results as coming from the local cache

Every successful reader result SHALL contain a second text content item that states `source: local-cache`, the PID of the process holding TDLib, the number of records whose data could not be decoded, and, for each chat the result covers, the date of the newest message for that chat in the local cache as a calendar date in the server's local time zone (or that the cache holds no message for it). The note SHALL state that the cache contains only messages TDLib has loaded, so newer messages can exist on Telegram.

#### Scenario: Source note present

- **WHEN** `search_chats` is answered by the reader while process 4242 holds TDLib
- **THEN** the result has two content items, and the second contains `source: local-cache` and `4242`

#### Scenario: Source note states how old the cache is

- **WHEN** `get_chat_history` is answered by the reader for a chat whose newest cached message is dated 2026-04-30
- **THEN** the second content item states that the newest cached message for that chat is from 2026-04-30 and that newer messages can exist on Telegram

##### Example: freshness lines

The server's time zone is UTC+08:00.

| Chat | Newest cached message | Freshness line in the note |
| ---- | --------------------- | -------------------------- |
| 777 | Unix 1777507200 (2026-04-30) | chat 777: newest cached message 2026-04-30 |
| 888 | none | chat 888: no cached messages |


<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Undecodable records are reported, not guessed

When the internal data of a chat or message cannot be decoded, the reader SHALL still list the record with the fields it knows from table columns, SHALL set `type` to `unknown`, SHALL count the record in the source note, and SHALL NOT infer the missing values. For a message whose fixed prefix (flag words, `message_id`, sender user id, date) decodes and whose decoded `message_id` equals the `message_id` column, the reader SHALL also give the decoded `date` and `is_outgoing`. When the prefix has a flag bit TDLib 1.8.60 does not define, a version newer than TDLib 1.8.60, or a `message_id` different from the column, the message SHALL have only the fields from table columns.

#### Scenario: Message with an unknown content flag

- **WHEN** a message's `data` contains a flag the reader does not recognise
- **THEN** the message appears with `id`, `chat_id`, `sender` taken from the `sender_user_id` column, `type` set to `unknown` and no `text`, and the source note counts one undecodable record

#### Scenario: Message that stops before its content

- **WHEN** a message's `data` decodes up to its date but then carries forward information, which the reader does not decode
- **THEN** the message appears with `id`, `chat_id`, `sender` taken from the `sender_user_id` column, the decoded `date` and `is_outgoing`, `type` set to `unknown` and no `text`

##### Example: forwarded message

- **GIVEN** message 5242880 in chat 777 was sent by user 1001 at Unix time 1760000000, is not outgoing, and its `data` carries forward information
- **WHEN** `get_chat_history` is called with `chat_id` 777
- **THEN** the array contains `{"chat_id":777,"date":1760000000,"id":5242880,"is_outgoing":false,"sender":{"type":"user","user_id":1001},"type":"unknown"}`

<!-- @trace
source: telegram-all-sqlite-reader
updated: 2026-10-10
code:
  - che-msg.code-workspace
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatListTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift
  - plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
  - .agents/skills/spectra-review/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift
  - .agents/skills/spectra-verify/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalReaderError.swift
  - CLAUDE.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibProcessLock.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderChatDecodingTests.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalChat.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/db.sqlite
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderMessageDecodingTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift
  - .agents/skills/spectra-ingest/SKILL.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibProcessLockTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift
  - .agents/skills/spectra-debug/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/AutoFire.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibLifecycleTests.swift
  - .agents/skills/spectra-archive/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift
  - .agents/skills/spectra-apply/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.no-sqlite-key
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog
  - plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
  - .agents/skills/spectra-audit/SKILL.md
  - che-telegram-all-mcp/mcpb/manifest.json
  - .agents/skills/spectra-discuss/SKILL.md
  - che-telegram-all-mcp/CHANGELOG.md
  - .agents/skills/spectra-propose/SKILL.md
  - tests/che-telegram-mcp/test-wrapper-mcp-error.sh
  - .agents/skills/spectra-analyze/SKILL.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderDatabaseTests.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.sh
  - che-telegram-all-mcp/Package.swift
  - .agents/skills/spectra-drift/SKILL.md
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/DialogKind.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift
  - AGENTS.md
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/AuthorizationSettleTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/td.binlog.truncated
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift
  - tests/lib/wrapper_harness.sh
  - plugins/che-telegram-mcp/.claude-plugin/plugin.json
  - che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift
  - .claude-plugin/marketplace.json
  - tests/che-telegram-mcp/test-plugin-layout-mutations.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderRealDataComparisonTests.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift
  - che-telegram-all-mcp/Tools/reader-fixtures/generate.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/Fixtures/tdlib-1.8.60-test-dc/expected.json
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CLIBootstrapTests.swift
  - tests/che-telegram-mcp/test-wrapper-pid.sh
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
  - che-telegram-all-mcp/Sources/CTDLibSQLite/shim.c
  - plugins/che-telegram-mcp/README.md
  - .agents/skills/spectra-commit/SKILL.md
  - che-telegram-all-mcp/Sources/CTDLibSQLite/include/CTDLibSQLite.h
  - che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibBinlogReader.swift
-->

---
### Requirement: Names of content types that depend on the stored record

For the 12 internal content types that TDLib 1.8.60's `get_message_content_object` turns into more than one constructor, the reader SHALL determine `content_type` by this table and by nothing else. `f` is the 32-bit flag word that follows the content type; its lowest bit is bit 0. "Bits" is how many bits of `f` TDLib 1.8.60 defines.

| Internal type | Bits | What is read | `content_type` |
| --- | --- | --- | --- |
| `ChatJoinedByLink` 17 | 1 | record version 34 or newer: `f`; older: nothing, there is no flag word | bit 0 set: `messageChatJoinByRequest`; clear, or older: `messageChatJoinByLink` |
| `PaymentSuccessful` 30 | 11 | `f` | bit 6 clear: `messageUnsupported`; else bit 3 or 4 set: `messagePaymentSuccessfulBot`; else `messagePaymentSuccessful` |
| `Dice` 41 | 5 | record version 57 or newer: `f`; older: nothing, there is no flag word | bit 0 set: `messageStakeDice`; clear, or older: `messageDice` |
| `GroupCall` 43 | 2 | `f` | bit 0 set: `messageVideoChatEnded`; else bit 1 set: `messageVideoChatScheduled`; else `messageVideoChatStarted` |
| `TopicEdit` 50 | 6 | `f` | bit 1 set: `messageForumTopicIsClosedToggled`; else bit 0 or 3 set: `messageForumTopicEdited`; else omitted |
| `StarGiftUnique` 72 | 19 | `f` | bit 6 set: `messageRefundedUpgradedGift`; clear: `messageUpgradedGift` |
| `SuggestedPostApproval` 82 | 6 | `f` | bit 5 set: `messageSuggestedPostApprovalFailed`; else bit 4 set: `messageSuggestedPostDeclined`; else `messageSuggestedPostApproved` |
| `ChatChangePhoto` 13 | 4 | `f`, then the 64-bit photo id | id -2: `messageUnsupported`; else `messageChatChangePhoto` |
| `SuggestProfilePhoto` 51 | 4 | `f`, then the 64-bit photo id | id -2: `messageUnsupported`; else `messageSuggestProfilePhoto` |
| `RequestedDialog` 53 | 1 | record version 52 or newer: `f`, then with bit 0 set one 64-bit chat id, with bit 0 clear a 32-bit count and the first of that many ids; older: one chat id, there is no flag word | no id, a first id that names no chat, or more than one id with a first that is not a user: `messageUnsupported`; first id a user: `messageUsersShared`; a group, supergroup or channel: `messageChatShared`; a secret chat: omitted |
| `DialogShared` 66 | 0 | `f`, a 32-bit count, then the first entry's flag word, which defines 4 bits, and its 64-bit chat id | no entry, or a first id that names no chat: `messageUnsupported`; first id a user: `messageUsersShared`; a group, supergroup or channel: `messageChatShared`; a secret chat: omitted |
| `PaidMessagesPrice` 74 | 1 | `f`, then the kind of the message's chat | a channel that is not a supergroup: `messageDirectMessagePriceChanged`; any other chat: `messagePaidMessagePriceChanged`; a channel or supergroup without a readable record in the cache: omitted |

The reader SHALL read nothing else of the content, and SHALL look up the record of the chat only for a `PaidMessagesPrice` message in a channel or supergroup. It SHALL omit `content_type`, and keep `type` `other`, when the record ends before a field the table names, when a flag word has a bit that TDLib 1.8.60 does not define for it, and when a count is negative or stands for more entries than the rest of the record can hold. A `TopicEdit` record with none of the bits 0, 1 and 3 is a topic that was hidden or shown: TDLib does not store the flag that says so, and names the stored record otherwise than the live message, so the reader does not name it.

TDLib replaces content it rejects when it loads a message with `messageUnsupported`. The reader SHALL give that name only in the cases the table lists. Any other content TDLib rejects, such as a dice with an invalid value or a further id in a `RequestedDialog` that is not a user, keeps the name the table gives.

#### Scenario: Type decided by its flag word

- **WHEN** the reader decodes a message whose internal content type is `ChatJoinedByLink`, `PaymentSuccessful`, `Dice`, `GroupCall`, `TopicEdit`, `StarGiftUnique` or `SuggestedPostApproval`
- **THEN** `content_type` is the constructor the bits of the flag word select

##### Example: joining by link or by request

- **GIVEN** `ChatJoinedByLink` records of version 57 with the flag words 0 and 1, of version 34 with the flag word 1, and of version 33 with nothing after the type
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageChatJoinByLink`, `messageChatJoinByRequest`, `messageChatJoinByRequest` and `messageChatJoinByLink`

##### Example: a payment

- **GIVEN** `PaymentSuccessful` records whose flag words have bit 6; bits 6 and 3; bits 6 and 4; and bit 3 alone
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messagePaymentSuccessful`, `messagePaymentSuccessfulBot`, `messagePaymentSuccessfulBot` and `messageUnsupported`

##### Example: a dice and a stake dice

- **GIVEN** `Dice` records of version 57 with the flag words 0 and 1, and of version 56 with an emoji right after the type
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageDice`, `messageStakeDice` and `messageDice`

##### Example: a video chat

- **GIVEN** `GroupCall` records whose flag words have no bit, bit 1, bit 0, and bits 0 and 1
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageVideoChatStarted`, `messageVideoChatScheduled`, `messageVideoChatEnded` and `messageVideoChatEnded`

##### Example: an edited forum topic

- **GIVEN** `TopicEdit` records whose flag words have bits 0 and 4, bit 3, bits 1 and 2, bit 1, and bits 0 and 1
- **WHEN** the reader decodes them
- **THEN** the first two have the `content_type` `messageForumTopicEdited` and the other three `messageForumTopicIsClosedToggled`

##### Example: a topic hidden or shown is not named

- **GIVEN** `TopicEdit` records with the flag word 0 and with bit 5 alone
- **WHEN** the reader decodes them
- **THEN** both have `type` `other` and no `content_type`

##### Example: an upgraded gift

- **GIVEN** `StarGiftUnique` records whose flag words have bit 3, and bits 3 and 6
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageUpgradedGift` and `messageRefundedUpgradedGift`

##### Example: a suggested post

- **GIVEN** `SuggestedPostApproval` records whose flag words have bit 0, bit 4, bit 5, and bits 4 and 5
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageSuggestedPostApproved`, `messageSuggestedPostDeclined`, `messageSuggestedPostApprovalFailed` and `messageSuggestedPostApprovalFailed`

#### Scenario: Type decided by a field after its flag word

- **WHEN** the reader decodes a message whose internal content type is `ChatChangePhoto`, `SuggestProfilePhoto`, `RequestedDialog` or `DialogShared`
- **THEN** `content_type` follows from the photo id, or from the first chat id and how many there are

##### Example: a changed chat photo

- **GIVEN** `ChatChangePhoto` records with the photo ids 7, 0 and -2
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageChatChangePhoto`, `messageChatChangePhoto` and `messageUnsupported`

##### Example: a suggested profile photo

- **GIVEN** `SuggestProfilePhoto` records with the photo ids 7 and -2
- **WHEN** the reader decodes them
- **THEN** their `content_type` is `messageSuggestProfilePhoto` and `messageUnsupported`

##### Example: chats shared by a request button

- **GIVEN** `RequestedDialog` records of version 57 that hold the ids in this table, with bit 0 set for one id and clear otherwise, and records of versions 52 and 51 that hold the id 1001, the latter without a flag word

| Ids | `content_type` |
| --- | --- |
| 1001 | `messageUsersShared` |
| -555 | `messageChatShared` |
| -1000000000777 | `messageChatShared` |
| 0 | `messageUnsupported` |
| -1999999999999 | omitted |
| none | `messageUnsupported` |
| 1001, 1002 | `messageUsersShared` |
| -555, 1001 | `messageUnsupported` |

- **WHEN** the reader decodes them
- **THEN** their `content_type` is the one in the table, and `messageUsersShared` for the records of versions 52 and 51

##### Example: chats shared with their names

- **GIVEN** `DialogShared` records with no entry, with one entry for the ids 1001, -555, 0 and -1999999999999, and with two entries, 1001 and 1002, where each entry carries a first name
- **WHEN** the reader decodes them
- **THEN** they have the `content_type` `messageUnsupported`, `messageUsersShared`, `messageChatShared`, `messageUnsupported`, none, and `messageUsersShared`

#### Scenario: Paid message price goes by the chat

- **WHEN** the reader answers with a `PaidMessagesPrice` message
- **THEN** `content_type` follows from the kind of the message's chat, which is looked up at most once for each answer

##### Example: a paid message price in each kind of chat

- **GIVEN** the cache holds a `PaidMessagesPrice` message in a channel, in a supergroup, in the private chat 777, and in a channel whose record is missing
- **WHEN** `get_chat_history` is called for each
- **THEN** the messages have the `content_type` `messageDirectMessagePriceChanged`, `messagePaidMessagePriceChanged`, `messagePaidMessagePriceChanged`, and none

#### Scenario: Record that does not say

- **WHEN** a record of one of the 12 types ends before a field the table names, or has a flag bit TDLib 1.8.60 does not define
- **THEN** the message has `type` `other` and no `content_type`

##### Example: a record cut short

- **GIVEN** for each of the 12 types, a version 57 record cut anywhere before the end of the last field the table names, and a `RequestedDialog` record and a `DialogShared` record without names whose count is -1 or one more than the entries it holds
- **WHEN** the reader decodes them
- **THEN** each has `type` `other`, its date and its sender, and no `content_type`

##### Example: an undefined flag bit

- **GIVEN** for each of the 12 types, a version 57 record whose flag word also has the lowest bit TDLib 1.8.60 does not define, and one with bit 31, and a `DialogShared` record whose first entry's flag word has bit 4
- **WHEN** the reader decodes them
- **THEN** each has `type` `other` and no `content_type`
