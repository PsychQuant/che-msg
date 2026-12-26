## Problem

`telegram-all` 的 `send_message` 拿到 TDLib 回傳的訊息就回報成功，但那時訊息可能還在送；送出失敗不會回報，回傳的 `id` 是暫時的，送出後就失效。`forward_messages` 有同樣的問題，而且只要一則訊息不能轉傳，整個呼叫就回報解碼錯誤，同一批其他訊息其實已經轉出。（PsychQuant/che-msg#130）

## Root Cause

- `TDLibClient.sendMessage` 與 `TDLibClient.forwardMessages` 不看訊息的 `sendingState` 就回答。送出結果（`updateMessageSendSucceeded`、`updateMessageSendFailed`、`updateDeleteMessages`）在 #116 之後已經記進 `SendResultWaiter`，只是這兩條路沒有去取。
- TDLib 的 `forwardMessages` 對不能轉傳的訊息在結果裡放 `null`，TDLibKit 卻把結果解成不允許 `null` 的 `[Message]`，一個 `null` 就讓整個回答解碼失敗。
- 從 update 來的失敗沒有套用 TDLib「code 406 的訊息不能顯示」的規則，`tdlibCall` 有，update 這條路沒有。

## Proposed Solution

- 把 `sendFiles` 裡「先看送出狀態，還在送就等 `SendResultWaiter`」那段抽成共用的 `settle`，檔案、文字、轉傳三條路都走它；另加 `respond` 把結果套到訊息物件上。兩者都不碰 TDLib。
- `send_message` 等到結果才回答：送到了，`id` 換成新 id、加 `status: "sent"`；失敗與被刪除回報為錯誤；逾時回 `status: "unconfirmed"`，保留暫時 id，附 `note`。新增 `timeout_seconds`（1–1800，預設 60）。
- `forward_messages` 改送原始查詢、自己逐則讀結果，`null` 是那一則不能轉傳；回傳陣列，順序同 `message_ids`，每項帶 `source_message_id` 與 `status`；TDLib 接受請求之後不回報為 MCP 錯誤。新增 `timeout_seconds`（同上）。
- 失敗結果一律經 `SendOutcome.failure` 建立，code 406 時訊息清空。
- CLI `send` 的文字路徑走同一個 `sendMessage`；`--timeout` 省略時文字 60 秒、傳檔 300 秒。

## Non-Goals (optional)

- 逾時後取消送出。
- 真實帳號上的傳送驗證（與 #116 尚未做的真實傳送是同一件事）。
- `send_document`／`send_photo` 的回報格式。

## Success Criteria

- `send_message` 只在 TDLib 確認送到後回 `status: "sent"`，此時 `id` 是新 id；失敗與被刪除是錯誤結果；逾時是 `unconfirmed` 且附 `note`。
- `forward_messages` 一則不能轉傳時，其他各則仍照實回報，整個呼叫不是錯誤。
- code 406 的失敗在三支傳送工具的回答裡訊息都是空字串。
- `swift test --skip E2ETests`（che-telegram-all-mcp）全部通過，新測試帶 `spec-example:` 標記。

## Impact

- Affected specs: telegram-all-lib, telegram-file-sending, telegram-all-cli
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibRequests.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendSettleTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift
  - Removed: none
