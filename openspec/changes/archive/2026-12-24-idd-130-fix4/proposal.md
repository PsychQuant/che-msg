## Problem

- PR #140 的四輪 verify 都擋在同一類問題：規格對 TDLib 轉傳回覆的承諾比程式寬。第 4 輪的三個例子（送出狀態是數字、型別是 `null`、錯誤碼超出 32 位元）TDLib 都不曾見過會送。
- `telegram-all send` 在 stderr 寫不出去時（例如 `2</dev/null`）因未接住的例外結束，而訊息其實已經被 TDLib 接受。

## Root Cause

- 第 3 輪把規則寫成「欄位的型別是 TDLib 規定的才使用，其餘一律算讀不出來」。這是對所有可能輸入的承諾，每次修正之後仍找得到沒檢查到的組合。
- 結束前的提示用 `FileHandle.write(_:)` 寫出，它寫不出去時拋的是 Objective-C 例外，Swift 接不住。

## Proposed Solution

- requirement 改成封閉的列舉：回覆偏離 TDLib 格式的四種情況算讀不出來；其他偏離只保證拒絕仍回報為錯誤，已接受的要求每個 id 有一筆、順序不變、不回報為錯誤。維護者 2026-12-24 決定。讀取的程式不變。
- 隨機測試對列舉內的情況逐筆核對，對其他偏離只核對保證的部分。
- 提示改用會回傳錯誤的寫法，寫不出去時只少了提示，結束碼不變。

## Non-Goals

- 不替列舉以外的偏離加檢查。已知的代價：收到這種回覆時，可能把沒送成的訊息報成 `sent`。
- 鑰匙圈查詢的診斷訊息用同一種寫法（`KeychainCredentials.swift`），不在這張 issue 的範圍，另開 issue。

## Success Criteria

- `SendCommandTests` 的新測試在修正前因例外失敗，修正後通過。
- `ForwardResultTests`、`ForwardAnswerFuzzTests`、`SendSettleTests` 通過；三個離線測試目標全部通過。
- `spec-change.py links` 回 `ok`。

## Impact

- Affected specs: telegram-all-lib（修改「forward_messages reports each message's result」）、telegram-all-cli（修改「CLI send attaches files」）
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift, che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardAnswerFuzzTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendSettleTests.swift, che-telegram-all-mcp/Tests/TelegramAllCLITests/SendCommandTests.swift, che-telegram-all-mcp/CHANGELOG.md
  - New: (none)
  - Removed: (none)
