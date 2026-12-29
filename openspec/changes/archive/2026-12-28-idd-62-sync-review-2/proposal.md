## Problem

第二次審查同步程序（#62）找到幾個小缺口：

- 被取消的歸檔可能在連線結束之前送出錯誤，client 就分不出歸檔是被放棄的。
- TDLib 短暫離開已登入狀態又回來時，socket 不再出現。
- 最後一筆狀態紀錄可能還寫著 `connectionStateReady`。
- `sync status` 把已經不持有 TDLib 的程序寫成正在同步，或說它會再試；屬性清單被改過時，不說 launchd 仍然載入著。
- 執行檔是相對路徑的屬性清單被當成自己的。
- 取消發生在檔案準備期間時，那個檔案還是會出現。

## Root Cause

取消、連線與檔案改名之間的先後沒有寫死；狀態檔的內容被當成現況，而不是持有者最後寫下的紀錄。

## Proposed Solution

- 先結束連線，再取消請求。
- TDLib 再次已登入、先前的請求也結束之後，重新開 socket。
- 只有 `syncing` 的紀錄帶連線狀態。
- `sync status` 對照鎖的持有者，不符時寫成最後紀錄的狀態；只有 agent 已載入時才說會再試。
- 執行檔不是絕對路徑的屬性清單不算自己的。
- 檔案改成正式名稱之前再檢查一次取消。

另外三處修正沒有新的可觀察規則：安裝在登入檢查之後、卸載之前再看一次屬性清單；放回原來的 agent 時，檔案還在就不重寫；等待登入而關閉 TDLib 的期間收到結束訊號，紀錄寫成 `stopped`。

## Non-Goals

- `design.md` 的 Risks 列出的幾種情形，審查之後決定接受。

## Success Criteria

- 每條新的可觀察規則都有 Example 與標記的測試，修正前失敗、修正後通過。

## Impact

- Affected specs: telegram-sync-process（修改三條 requirement）、telegram-chat-archive（修改一條）
- Affected code:
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/SyncAgentStatusTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SyncAgentTestCase.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncRelay.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncProcess.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncAgent.swift, che-telegram-all-mcp/Sources/TelegramAllLib/Sync/SyncAgent+Status.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveMedia.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveDayFile.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
