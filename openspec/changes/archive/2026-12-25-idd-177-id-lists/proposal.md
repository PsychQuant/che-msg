## Problem

`delete_messages`、`mark_as_read` 與 `create_group` 的 id 清單裡混進讀不出整數的項目時，那一項被默默丟掉，其餘照做，回答裡也不提（#177）。

## Root Cause

`Server.swift` 的 `int64ArrayArg` 用 `compactMap` 讀清單，只有全部讀不出來時才回錯誤。

## Proposed Solution

四個收 id 清單的工具（加上已經這樣做的 `forward_messages`）用同一個讀法：逐項讀，有一項不是整數就回錯誤、指出是第幾項，什麼都不做。

## Non-Goals

- `archive_chat_to_markdown` 的 `retry_media_message_ids`，它已經逐項檢查。
- 檢查 id 是否存在或屬於誰，那由 TDLib 回答。

## Success Criteria

- Example「id lists」的每一列都有測試，修正前失敗、修正後通過；三個工具都用這個讀法。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SendResultToolsTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/IdListArgTests.swift
  - Removed: (none)
- Affected specs: telegram-all-lib（新增一條 requirement）
