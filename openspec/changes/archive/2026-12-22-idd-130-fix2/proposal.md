## Problem

第 2 輪 verify（PR #140）指出 TDLib 回覆裡的物件在看型別之前就被整個解碼：未知的送出狀態帶有別的 `error` 時不會被等待；失敗狀態沒有錯誤資料時，工具自己補上「send failed」；`message` 不是字串的拒絕回覆被當成已受理。

## Root Cause

解碼的順序是先欄位、後型別，不相干的欄位因此決定了結果。requirement 沒有寫明由型別決定。

## Proposed Solution

- requirement 寫明：由型別決定怎麼讀。失敗狀態要有 TDLib 的錯誤才算 `failed`；其他狀態一律等待；`error` 型別一律是拒絕。
- 隨機測試改為逐筆核對預期的狀態、id、錯誤與說明。
- CLI 的 requirement 寫明結束提醒在 standard error，與現在的行為相同。

## Non-Goals

- 更新（update）的讀取與記錄順序（#145、#146）。

## Success Criteria

- 新測試在修正前失敗、修正後通過；三個離線測試目標全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibRequests.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardAnswerFuzzTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/RawAnswerTests.swift, plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: (none)
  - Removed: (none)
- Affected specs: telegram-all-lib（修改 requirement「forward_messages reports each message's result」）、telegram-all-cli（修改 requirement「CLI send attaches files」）
