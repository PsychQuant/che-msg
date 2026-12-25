## Problem

第 1 輪 verify 找到的缺陷：

- 相簿裡一個檔案在上傳時被限流，TDLib 會讓同一本相簿的其他檔案以 400「Group send failed」失敗，而且不能重送。工具只重送被限流的那一個，它會單獨送出，離開相簿，也可能少了說明文字。
- 時間快到時，已經記錄的結果沒有再讀一次，送達的檔案可能回報成 `unconfirmed`。
- 兩組都在等待時，後面的一組可能先送出。
- 本機快取把傳給自己的訊息存成不是 outgoing，所以「儲存的訊息」裡沒送出的檔案在 `lines` 格式是 `in`。
- 等待重送期間讀紀錄會看到 `failed`，沒有任何地方說它可能還會送出。
- 規格與程式不一致：`telegram-local-reader` 沒有列出 `sending_state`；內容解不開而旗標讀得到的紀錄會帶這個欄位。

## Root Cause

- 重送以單一檔案的失敗狀態判斷，沒有看同一組的其他檔案。
- 迴圈在時間到時直接結束；每一組各自計時。
- `lines` 的方向先看 `is_outgoing`，再看 `sending_state`。

## Proposed Solution

- 同一組有檔案失敗而且不能重送時，整組都不重送，立刻照實回報。
- 迴圈結束後再讀一次已經記錄的結果；後面的組不早於前面還在等的組。
- 有 `sending_state` 的訊息，方向一律是 `out-<狀態>`。
- 工具說明、README 與 skill 補上「執行中的呼叫可能還會送出」與相簿的情形；三份規格改成與程式一致。

## Non-Goals

- 不自動把整本相簿當成新訊息再送一次：那會留下舊的失敗訊息，而且 TDLib 沒有提供重送這種訊息的方法。

## Success Criteria

- `FileSendsTests`、`SendingStateTests` 與 `HistoryLinesTests` 的新檢查在修正前失敗、修正後通過；三個離線測試目標全部通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: telegram-file-sending（修改「Files are sent in groups of at most ten」「A file held back by the rate limit is sent again」）、telegram-history-export（修改「Messages that were not sent are marked」「`get_chat_history` line format」）、telegram-local-reader（修改「Reader answers five tools with the TDLib-mode JSON fields」）
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/FileSends.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/FileSendsTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendingStateTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/HistoryLinesTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/send/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: (none)
  - Removed: (none)
