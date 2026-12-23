## Problem

`send_document` 與 `send_photo` 送出檔案後，等 TDLib 回報每個檔案的結果。#116 之後的審查找到六個情況，回報的結果會錯或遺失（#141 到 #146）：

1. 先收到「失敗」再收到「刪除」時，失敗的原因被蓋掉（#141）。
2. 逾時的那一刻才到的結果，會不會被採用要看排程（#142）。
3. 同一則訊息等兩次時，第二次拿不到結果；兩個呼叫同時等同一則時，先等的那個永遠不會返回（#143）。
4. 建立後面幾組超過一小時時，第一組的結果被丟掉（#144）。
5. 失敗的更新讀不到新的訊息 id 時，整筆被忽略（#145）。
6. 每個更新各用一個 `Task` 記錄，順序沒有保證（#146）。

## Root Cause

`SendResultWaiter` 是 actor，結果以訊息為單位保存與交出：後到的結果覆寫先到的、讀過就移除、每則訊息只放得下一個等待者、逾時逐則處理、過期清理不知道有呼叫還在進行。更新處理函式是同步的，要呼叫 actor 只能另開 `Task`，於是丟掉 TDLibKit 序列佇列原有的順序。讀更新 JSON 時，只有成功才用得到的新訊息 id 被當成兩種更新都必須有的欄位。

## Proposed Solution

- `SendResultWaiter` 改成以鎖保護的類別，`record` 是同步的；更新處理函式在返回之前就記錄好（6）。
- 第一個結果留下，讀過也不移除（1、3）。
- 每次呼叫只有一個等待，逾時時一步決定全部檔案（2、3）。
- 傳送進行中時，不丟掉它開始之後記錄的結果（4）。
- 失敗的更新不需要新的訊息 id（5）。

## Non-Goals

- `send_message` 與 `forward_messages` 的結果等待屬於 #130（PR #140），不在這裡改。`results(for:timeout:)` 的介面不變。
- 錯誤內容本身讀不出來的失敗更新仍然略過。

## Success Criteria

- `swift test --package-path che-telegram-all-mcp --skip E2ETests` 通過，每個新的 Example 都有對應的測試，而且在修正前的程式上會失敗或無法編譯。

## Impact

- Affected specs: telegram-file-sending
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendResultWaiterTests.swift, che-telegram-all-mcp/CHANGELOG.md
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/SendResultOrderTests.swift
  - Removed: (none)
