## Problem

#151 的審查留下三個小問題（#157）：

1. `dump_chat_to_markdown` 接受 `/.vol/<device>/<inode>/x.md`，即使那個 inode 是 `.claude/rules`。`archive_chat_to_markdown` 與 `download_message_media` 也一樣。
2. `telegram-all history --dump-markdown` 先開 TDLib、等登入，才看路徑；沒登入的人看到的是登入錯誤。
3. `MarkdownExporterContractTests.testARelativeAgentInstructionFileIsRefused` 用測試行程的目前目錄，checkout 在 `.claude` 底下時會失敗。

## Root Cause

第 1 點：路徑檢查靠 `realpath` 解析，它對 `/.vol` 路徑會失敗；解析不了的路徑照原樣判斷，所以放行。第 2 點：檢查只在 `MarkdownExporter` 裡，那時已經登入。

## Proposed Solution

- `realpath` 失敗時改問檔案系統這個項目的完整路徑（`getattrlist` 的 `ATTR_CMN_FULLPATH`）。所有用到同一個解析的檢查（`.claude`、agent 指令檔、export root、git work tree 的 warning）一起涵蓋。
- CLI 在讀 API 憑證之前先檢查路徑。
- 測試改用自己的暫存目錄。

## Non-Goals

- 不禁止 `/.vol` 路徑：指到一般目錄的照常可用。
- CLI 的 `--since`、`--until` 仍在登入之後才檢查，issue 沒有提到。

## Success Criteria

- `swift test --package-path che-telegram-all-mcp --skip E2ETests` 通過，三個新的 Example 都有對應的測試。

## Impact

- Affected code:
  - New: che-telegram-all-mcp/Tests/TelegramAllCLITests/HistoryCommandTests.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ExportRoot.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveLocation.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ArchiveToolArgs.swift, che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
- Affected specs: telegram-history-export, telegram-chat-archive
