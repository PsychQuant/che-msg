## Problem

#116 合併之後的檢查找到四個情形，`send_document`、`send_photo` 與 `telegram-all send --file` 說錯或做錯（#205）。都是讀程式找到的，沒有對 Telegram 重現。

1. TDLib 可能已經收下檔案、但答案讀不懂或少了訊息時，檔案回報 `failed`。呼叫端會再送一次，對方可能收到兩次。重送時遇到不是 TDLib 自己的錯誤也一樣。
2. 呼叫取消之後，下一本相簿照樣送出。
3. `send_photo` 只讀型別與尺寸，標頭之後就斷掉的檔案也能通過。
4. TDLib 以「Too Many Requests: retry after N」拒絕整個請求時，檔案立刻失敗，即使等待的時間在 `timeout_seconds` 之內。

## Root Cause

- 送出各組的迴圈在 `sendFiles` 裡，把任何錯誤都當成失敗，沒有看是不是取消了；沒有 TDLib 就測不到。
- `FileSends` 用 `try?` 送重送的請求，分不出 TDLib 的拒絕與其他錯誤。
- ImageIO 對標頭完整、圖解不開的檔案仍然給尺寸，也給一張空的縮圖。

## Proposed Solution

- 迴圈搬進 `FileSends.send`，請求以 closure 傳入，用假的時鐘與答案測試。
- 只有 TDLib 自己的錯誤（或沒有送出請求）才是 `failed`，其他是 `unconfirmed`；後面沒送出的檔案寫明沒有送出。
- 取消之後不再送下一組。
- `ImageProbe` 解出第一張圖的小縮圖；縮圖是空的時候，才讀整張圖分辨「解不開」與「全透明或全黑」。
- 429 而且寫了等待秒數的請求，照 #181 的規則等完再送，次數與時間合併計算，送出之前不送後面的組。`timeout_seconds` 從第一個請求開始算。

## Non-Goals

- 不檢查圖片是否完整：能解出一部分的檔案照樣送出。
- 不改 `send_message` 與 `forward_messages`。

## Success Criteria

- `FileSendsTests` 與 `SendPlanTests` 的新測試在修正前失敗、修正後通過；離線測試全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: telegram-file-sending（修改三條 requirement，新增兩條）
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/FileSends.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendPlan.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendReport.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/FileSendsTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendPlanTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendReportTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFilesContentTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendResultOrderTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md
  - New: (none)
  - Removed: (none)
