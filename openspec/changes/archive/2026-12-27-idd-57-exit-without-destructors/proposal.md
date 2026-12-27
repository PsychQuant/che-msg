## Problem

telegram-all 的 server 結束時偶爾以 SIGSEGV 結束（#57 的 B）。#58 之後 TDLib 不在啟動時開啟，issue 裡那個步驟已經碰不到；但用過 TDLib 的行程在結束時仍可能遇到同一種競態。這是從當機報告與 TDLibKit 的原始碼推論的，沒有重現，也沒有量測頻率。

## Root Cause

TDLibKit 的接收執行緒不停地呼叫 `td_receive`，TDLib 關閉之後也一樣，因為它的 manager 活到行程結束。一般的 `exit` 會執行 C++ 靜態物件的解構，那個執行緒這時可能還在 TDLib 裡使用它們。`telegram-all` 的指令結束時也是這樣。

## Proposed Solution

- server：`run()` 返回之後（請求已回答、TDLib 已關閉），清空標準輸出與標準錯誤的緩衝，再以 `_exit` 結束，結束碼不變（正常 0，錯誤 1）。
- `telegram-all`：每個指令同樣結束，印出的文字與結束碼不變。

## Non-Goals

- SIGTERM 與 SIGINT：照 lifecycle 規格，server 不處理訊號。
- `--version`、`--help` 與不認得的旗標：不會開 TDLib，照舊以 `exit` 結束。
- 停下 TDLibKit 的接收執行緒：它沒有提供停止的方法。

## Success Criteria

- 兩個執行檔結束時不執行 `atexit` 函式，輸出完整、結束碼不變；新測試在修正前失敗、修正後通過。

## Impact

- Affected specs: telegram-tdlib-lifecycle（新增一條 requirement）、telegram-all-cli（新增一條 requirement）
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/ProcessExit.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ProcessExitTests.swift
  - Modified: che-telegram-all-mcp/Sources/CheTelegramAllMCP/main.swift, che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift, che-telegram-all-mcp/Package.swift, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
