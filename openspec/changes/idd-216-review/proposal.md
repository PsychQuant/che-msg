## Problem

審查同步程序代做的傳送（#216）找到幾個缺口：

- 安裝的同步程序不知道 session 的 `GH_CONFIG_DIR`，檔案在兩次檢查之間被換成那裡的檔案時會送出。
- 同步程序不認得的呼叫被當成讀不懂的請求，使用者看不到「更新 telegram-all」的建議；和一個認得的呼叫放在一起時，還會照跑認得的那個。
- 太長的請求只說「送不出去」。
- 工具說明沒有提到 `sync_process_unavailable`。
- client 離開後，傳文字的呼叫還會等結果，最久 `timeout_seconds`。

## Root Cause

檢查規則讀的是各自程序的環境變數；解碼器略過不認得的名稱；等待傳送結果的步驟不看取消。

## Proposed Solution

- 傳檔案的呼叫多一個必填欄位，列出 server 知道的受保護目錄；同步程序只拿來多擋，不拿來放行。
- 先看呼叫的名稱：不是恰好一個就拒絕，不認得就用「不認得的請求」拒絕。
- server 不送超過上限的請求，並說明長度與上限。
- 會改變東西的工具，說明裡都有同一句話。
- 文字與轉寄被取消時不再等結果。檔案照舊等上傳結束，因為 TDLib 可能在呼叫結束後關閉。

## Non-Goals

- 自己寫 socket 的程式可以不列出目錄；同一個使用者的程式本來就讀得到那些檔案。

## Success Criteria

- 每條新的可觀察規則都有 Example 與標記的測試，修正前失敗、修正後通過。

## Impact

- Affected specs: telegram-sync-process、telegram-tdlib-lifecycle、telegram-file-sending、telegram-chat-archive、telegram-all-lib
- Affected code:
  - New: (none)
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/SendFileCheck.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TelegramCall.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRequest.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRelay.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRelayClient.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/TelegramCallArguments.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/SyncProcessHandOver.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
