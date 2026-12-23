## Problem

`che-telegram-bot-mcp` 有三處用 `JSONSerialization.data(withJSONObject:)` 寫 JSON：每個 Bot API 請求的內容、MCP 工具的回答、`telegram-bot` 指令的輸出。值不是合法 JSON 時（NaN、無限大、`Date` 等型別），行程會直接結束，呼叫端的 `catch` 收不到錯誤。

## Root Cause

這個呼叫對不合法的值丟出 Objective-C 的 `NSInvalidArgumentException`，Swift 的 `try` 與 `catch` 接不到。三處都沒有先用 `JSONSerialization.isValidJSONObject(_:)` 檢查。

## Proposed Solution

- `TelegramBotAPI` 新增一個寫 JSON 的地方：先檢查再寫，不合法就丟 `TelegramError`。三處都改用它。
- 請求與回答用兩種錯誤：請求沒有送出；或 Telegram 已經執行、只是回答寫不出來，訊息提醒重複呼叫會重複執行。

## Non-Goals

- 不改 `che-telegram-all-mcp` 的同類寫法（#102）。
- 不檢查座標是否落在地理範圍內；超出範圍的座標照舊由 Telegram 回答。

## Success Criteria

- NaN、無限大與 `Date` 的請求參數得到可處理的錯誤，沒有送出 HTTP 請求；`swift test --package-path che-telegram-bot-mcp` 全部通過。

## Impact

- Affected specs: 新增 telegram-bot-api
- Affected code:
  - New: che-telegram-bot-mcp/Sources/TelegramBotAPI/TelegramJSON.swift, che-telegram-bot-mcp/Tests/CheTelegramBotMCPTests/TelegramJSONTests.swift, che-telegram-bot-mcp/Tests/CheTelegramBotMCPTests/StubbedTelegram.swift
  - Modified: che-telegram-bot-mcp/Sources/TelegramBotAPI/TelegramAPI.swift, che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift, che-telegram-bot-mcp/Sources/telegram-bot/TelegramBotCLI.swift, che-telegram-bot-mcp/Package.swift, che-telegram-bot-mcp/CHANGELOG.md
  - Removed: (none)
