## Problem

`che-telegram-all-mcp` 有九個地方把值寫成 JSON，都以 `try?` 或 `try` 處理失敗。值裡有 JSON 放不下的東西（NaN、無限大、日期）時，`JSONSerialization` 丟的是 Objective-C 例外，Swift 接不住，整個 server 停掉；寫好的備援從來沒有作用。

## Root Cause

寫入之前沒有先問這個值是不是 JSON 放得下的。備援寫在接不到那個例外的地方。

## Proposed Solution

- 整個套件只留一個寫 JSON 的地方（`JSONOutput`），先檢查再寫，不行就丟出 Swift 接得住的錯誤。
- 工具的答案寫不出來時回報錯誤，不回 `{}`：`{}` 會讓匯出寫出一份沒有訊息的檔案。
- 已經在 Telegram 上做了事的工具（傳送、編輯、轉寄、建立群組），錯誤要說明事情已經做了，重做會再做一次。
- 匯出讀不到訊息列表時停下，不寫檔。

## Non-Goals

- 內容固定的回覆（認證、登出、錯誤、封存摘要、匯出摘要）保留原本的備援文字，不改成錯誤。
- bot 的同一個問題已經在 #147 處理。

## Success Criteria

- `swift test --package-path che-telegram-all-mcp --skip E2ETests` 通過，新的測試在修正前的程式上會失敗。

## Impact

- Affected specs: telegram-all-lib, telegram-history-export
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/JSONOutput.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveMedia.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/AuthResponses.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ErrorResponses.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LogoutFlow.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONOutputTests.swift, che-telegram-all-mcp/CHANGELOG.md
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONRefusalTests.swift
  - Removed: (none)
