## Problem

第 5 輪 verify（PR #140）沒有擋下的問題，找到四個輕微的缺陷：

- `forward_messages` 的 `message_ids` 混進讀不出整數的項目時，那一項被默默丟掉，回答比清單少一筆。
- 「轉傳被接受之後不回報為錯誤」與 #102 的 requirement 字面上矛盾。
- `send` skill 把只適用 telegram-all 的說明也套到 telegram-bot。
- `telegram-all send` 寫提示時在標準錯誤上設的旗標，會留給共用同一條管線的其他程式。

## Root Cause

- 讀清單的函式用 `compactMap`；「每個 id 一筆」的承諾是這張 issue 新加的，讀清單的地方沒有跟著改。
- `F_SETNOSIGPIPE` 屬於開啟的檔案描述，不屬於程序。

## Proposed Solution

- `forward_messages` 有任何一項不是整數就回報錯誤，不轉傳任何訊息。
- requirement 寫明接受之後唯一可能的錯誤結果是 #102 的那一種。
- skill 寫明那句話只適用 telegram-all。
- 改成只在自己的程序內忽略 SIGPIPE，寫完就恢復。

## Non-Goals

- `delete_messages`、`mark_as_read`、`create_group` 的同一種讀法是既有行為，另開 issue #177。

## Success Criteria

- `SendResultToolsTests` 與 `SendCommandTests` 的新檢查在修正前失敗、修正後通過；三個離線測試目標全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: telegram-all-lib（修改「forward_messages reports each message's result」）
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SendResultToolsTests.swift, che-telegram-all-mcp/Tests/TelegramAllCLITests/SendCommandTests.swift, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md
  - New: (none)
  - Removed: (none)
