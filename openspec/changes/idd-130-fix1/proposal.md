## Problem

第 1 輪 verify（PR #140）指出 `forward_messages` 把「TDLib 明確說不能轉傳」與「TDLib 已受理、但回覆讀不出來」混在一起。讀不出訊息清單時整個呼叫變成錯誤；項目讀不出來時回報「could not forward」，但訊息可能已經轉出，呼叫者重做就會重複；項目不是物件時，伺服器會因為 Objective-C 例外而結束。

## Root Cause

`ForwardResult.read` 用同一個 `nil` 表示兩種情況，沒有清單時則拋錯。requirement 只寫「受理之後不得回錯誤」，沒有說讀不出來時該回報什麼。

## Proposed Solution

- requirement 寫明：只有 TDLib 回 `null` 才是「不能轉傳」；其他讀不出來的一律是 `unconfirmed`，附另一句說明。清單長度與要求的則數不同時，每一則都算讀不出來，因為位置對應沒有依據。
- 等待時使用回覆中的聊天 id；只有 `sent` 的項目帶訊息欄位。
- 新增 Example 與固定種子的隨機測試，從原始回覆測到最後的項目。

## Non-Goals

- `SendResultWaiter` 的既有問題（#141、#142、#143、#144）。

## Success Criteria

- 新測試在修正前失敗、修正後通過；`swift test --skip E2ETests` 全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFailure406Tests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendSettleTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFilesContentTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardAnswerFuzzTests.swift
  - Removed: (none)
- Affected specs: telegram-all-lib（修改 requirement「forward_messages reports each message's result」）
