## Problem

獨立審查 `idd/cluster-telegram-cache` 之後，成立的發現有兩類。別名與已讀位置會記錯：別人取了同一個名字，搜尋就把別名換成那個人的聊天室；兩個呼叫重疊、同步在讀取之後才完成，或積了 10,000 則以上新訊息時，已讀位置會跳過沒回傳的訊息，或永遠不動。快取的保護也有漏洞：繼承來的 macOS 存取項目、第二個檔名、過期才拿到的鎖、很大的版本號，以及 `.env.` 後面接組合字元的檔名。

## Root Cause

- 搜尋時順手記的別名和使用者要求記的別名沒有分開，兩種都會取代別的聊天室。
- 已讀位置依呼叫開始時讀到的值、以及答案寫好之後的同步狀態決定。
- 只檢查擁有者與權限位元。

## Proposed Solution

- 別名記下是不是用 `remember_as` 要求的；只有它能把別名移到別的聊天室。搜尋不能確定只有一個聊天室時不記。
- 已讀位置在鎖內重新核對，並以讀取期間的同步狀態為準；新參數 `allow_gap` 讓呼叫端明確選擇越過沒回傳的訊息。
- 移除快取目錄與檔案的存取項目，拒絕有第二個檔名的檔案，鎖過期就不用，版本號以整數比較，`.env.` 以 Unicode scalar 比較。
- 規格、README、工具說明寫明：已讀位置記的是伺服器回傳的、既有的 `.gitignore` 保持原樣、第一次讀取是起點、只保留成功的 `getMe`。

## Success Criteria

- 每個 Example 的測試在修正前失敗、修正後通過；`swift test --skip E2ETests` 全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: telegram-chat-cache, telegram-history-export, telegram-file-sending
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/ChatCacheStore.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/CacheDirectory.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/LastReadWindow.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibSyncState.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendFileCheck.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ChatCacheResponses.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: (none)
  - Removed: (none)
