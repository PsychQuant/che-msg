## Problem

MCP 工具 `send_location` 收到整數的 `latitude` 或 `longitude`（`25`，或寫成 `25.0`）時，回 `Error: latitude and longitude are required`，雖然兩個值都給了。

## Root Cause

MCP Swift SDK 把讀得成整數的 JSON 數字解成 `Value.int`，而工具用 `doubleValue` 讀座標；`doubleValue` 對 `.int` 回 nil，於是被當成沒有給。

## Proposed Solution

用 SDK 的 `Double(_:)`（預設的嚴格模式）讀座標，它接受整數與小數兩種 JSON 數字。

## Non-Goals

- 不接受字串座標：非嚴格模式會讀字串，而 `"nan"` 對 Swift 也是數字。
- 不檢查座標是否落在地理範圍內，照舊由 Telegram 回答。

## Success Criteria

- 整數、`25.0` 形式與小數座標都送出；字串與缺少的座標仍然被拒絕，而且沒有送出請求；`swift test --package-path che-telegram-bot-mcp` 全部通過。

## Impact

- Affected specs: 新增 telegram-bot-mcp-tools
- Affected code:
  - New: che-telegram-bot-mcp/Tests/CheTelegramBotMCPTests/SendLocationToolTests.swift
  - Modified: che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift, che-telegram-bot-mcp/Package.swift, che-telegram-bot-mcp/CHANGELOG.md
  - Removed: (none)
