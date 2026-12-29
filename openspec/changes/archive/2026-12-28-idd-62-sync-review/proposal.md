## Problem

審查 `add-resident-sync-process`（#62）找到幾處會出錯的地方，主要是：

- 同步程序放開 TDLib 時，超過 5 秒的歸檔仍在執行，鎖放開之後還可能寫檔，它的 client 也一直等。
- TDLib 沒有關閉時，同步程序照樣進入等待登入的 300 秒，鎖卻還在手上。
- 沒有持有鎖的同步程序也會寫狀態檔，可能蓋掉持有者的紀錄。
- `sync install` 與 `uninstall` 只看屬性清單的兩個欄位就當成自己的檔案；`launchctl print` 的任何錯誤都當成「沒有載入」；重裝失敗時舊的 agent 不見了。
- 沒有要求就從快取寫的歸檔，會讓 `/archive-telegram` 繼續跑剩下的聊天。

## Root Cause

「放開 TDLib」被當成一定會成功的一步，狀態檔沒有規定誰能寫，`launchctl` 與檔案的判斷用了比實際意思寬的條件。

## Proposed Solution

- 放開 TDLib 時，先取消超過 5 秒的歸檔並結束它的連線，等它真的結束才放開鎖。它不結束，或 TDLib 沒有關閉，就寫下原因並以錯誤結束程序，讓系統放開鎖、launchd 再啟動它。
- 狀態檔只在持有鎖時寫。等待的狀態不再寫進檔案，`sync status` 改從鎖與 launchd 判斷。
- TDLib 一不是已登入，就不再接受請求；排隊的請求開始執行時再檢查一次 `output_dir`。
- 登入檢查的 30 秒包含送出參數。
- 只有內容與產生的屬性清單完全相同的檔案才算自己的；只有狀態 113 表示沒有載入；載入失敗時放回原來的 agent。
- socket 的位置上只刪除 socket；心跳的荒謬數值算過期，不會讓程序中止；`/var/tmp` 也算暫存目錄。
- `/archive-telegram` 遇到沒有要求的快取歸檔就停止，並保留 `pending_media`。

## Non-Goals

- `design.md` 的 Risks 列出的幾種情形，審查之後決定接受。

## Success Criteria

- 每條新的可觀察規則都有 Example 與標記的測試，修正前失敗、修正後通過。

## Impact

- Affected specs: telegram-sync-process（修改七條 requirement）、telegram-chat-archive（新增一條，修改一條）、telegram-auth-coordination（修改一條）
- Affected code:
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveCancellationTests.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/Sync/, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibLifecycle.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveMedia.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/archive-telegram/SKILL.md, tests/che-telegram-mcp/test-archive-skill-sync-process.sh
  - Removed: (none)
