## Problem

重傳被限流的檔案時，有五種情況和規格的意思不符（#181 第 3 輪審查）：相簿裡還有檔案沒有結果，就先單獨重傳另一個；等待時間從讀到失敗才開始算；前一組要再等時，後一組先送出；時間到之後才記下的結果仍會改變回答；已取消、只剩等待的呼叫不會馬上結束。

## Root Cause

`FileSends` 把讀到結果的時間當成結果發生的時間，一次排好所有組的重傳順序就連續送出，而且只看已經失敗的檔案，不看還沒有結果的。

## Proposed Solution

結果連同發生的時間一起記下；每送一組就重新決定下一組；相簿的每個檔案都有結果之後才重傳。

## Non-Goals

- 相簿裡有檔案被使用者自己刪除時不重傳其餘檔案。

## Success Criteria

- 新增的四個 Example 都有測試，在修正前失敗。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/FileSends.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/FileSendsTests.swift
- Affected specs: telegram-file-sending（修改一條 requirement）
