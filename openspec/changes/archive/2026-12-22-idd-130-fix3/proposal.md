## Problem

三輪 verify（PR #140）擋下的都是同一類缺陷：讀 TDLib 對轉傳的回覆時，沒有核對物件與欄位的型別，讀不懂的內容因此變成確定的結果。

## Root Cause

requirement 逐例列出讀不出來的情況，沒有寫成一條涵蓋所有層級的規則。

## Proposed Solution

- requirement 寫明規則：物件的型別是預期的那一種才使用，欄位的型別是 TDLib 規定的才使用，其餘一律算讀不出來。
- 隨機測試在每一個讀取的層級（回覆、項目、送出狀態、錯誤）放入錯誤的型別，逐筆核對結果。
- 拒絕的回覆讀不出錯誤碼時，不帶訊息，因為那個錯誤碼可能是 406。

## Non-Goals

- 更新（update）的讀取與記錄順序（#145、#146）。

## Success Criteria

- 新測試在修正前失敗、修正後通過；三個離線測試目標全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibRequests.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardAnswerFuzzTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/RawAnswerTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendSettleTests.swift, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: (none)
  - Removed: (none)
- Affected specs: telegram-all-lib（修改 requirement「forward_messages reports each message's result」）
