## Why

同步程序（#62）持有 TDLib 的期間，傳送、編輯與查帳號資料的工具都被拒絕：要傳一則訊息，就得先結束同步程序，傳完再裝回去（#216）。

## What Changes

- 同步程序的 socket 多收一種請求 `call`：封閉的 18 個工具，每個都有具名欄位；登入與登出不在裡面。
- `call` 不必等歸檔，也不必等別的 `call`；client 離開時取消。歸檔與媒體下載照舊一次一個、做到完。
- 同步程序持有 TDLib 時，MCP server 把這 18 個工具交給它，結果與錯誤和 server 自己開 TDLib 時相同。
- 只交一次。沒有接手時說明原因，什麼都沒做；接手後沒有回答時，會改變東西的工具說「可能已經做了，先看聊天再重做」，不說重跑是安全的。
- 要傳的檔案由 server 與同步程序各檢查一次。

## Non-Goals

- `telegram-all` 的指令（例如 `telegram-all send`）不經過 socket。
- 不代替使用者重試，也不記錄送過的請求。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-sync-process`: socket 的第三種請求、兩條執行路線、結束時的規則
- `telegram-tdlib-lifecycle`: 同步程序持有 TDLib 時的路由、沒有回答時的錯誤、未同步的說明
- `telegram-file-sending`: 檔案檢查兩次、交給同步程序

## Impact

- Affected specs: telegram-sync-process、telegram-tdlib-lifecycle、telegram-file-sending
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/TelegramCall.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/TelegramCallArguments.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/TelegramCallTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SyncRelayCallTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/TelegramCallArgumentsTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SyncProcessCallToolTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/TDLibStandIn.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRequest.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRelay.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRelayClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncSocket.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncProcess.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/SyncProcessHandOver.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/SyncNote.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - Removed: (none)
