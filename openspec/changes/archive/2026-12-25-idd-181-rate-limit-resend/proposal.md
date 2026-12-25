## Problem

連續傳很多檔案時 Telegram 會限流（#181）。`send_document` 把被限流的檔案直接回報 `failed`，雖然 TDLib 說了要等幾秒。之後用 `get_chat_history` 核對時，沒送出的檔案看起來和已送出的一樣。

## Root Cause

讀傳送結果時丟掉了 TDLib 失敗狀態裡的 `can_retry` 與 `retry_after`；訊息的 JSON 沒有輸出 `sending_state`，本機快取的讀法也沒有取出失敗的旗標。

## Proposed Solution

- `send_document` 與 `send_photo`：TDLib 說可以重送、而且等待在 `timeout_seconds` 之內結束時，等完再用 `resendMessages` 重送，一組一次要求，最多 5 次。時間到了之後不再送。
- 每個檔案的回報加上 `waited_seconds`。
- 訊息物件加上 `sending_state`（`pending`、`failed`）；`lines` 格式的方向寫 `out-pending`、`out-failed`。

## Non-Goals

- `send_message` 與 `forward_messages` 的限流重試；TDLib 不能重送轉傳的訊息。
- 歸檔與匯出（#189）。
- TDLib 拒絕建立訊息時的重試：建立訊息在本機完成，不受這個限流影響。

## Success Criteria

- 新的 Example 都有測試，修正前失敗、修正後通過；`swift test --skip E2ETests` 全部通過。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendReport.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/FileSends.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/FileSendsTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SendingStateTests.swift
  - Removed: (none)
- Affected specs: telegram-file-sending（新增一條、修改兩條）、telegram-history-export（新增一條、修改一條）
