## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Archive request budget」：`ArchiveBudgetTests.alternatingBoundsContinueThreads` 斷言輪流使用兩個下界的 25 次呼叫各寫入一則回覆，預算 13 與 8 都是；以 `swift test --package-path che-slack-mcp --filter ArchiveBudgetTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1] 「Archive request budget」：沒有寫入新訊息的呼叫仍繼續一個被切斷的討論串；以 1.1 的指令驗證，`rangeDoesNotStarveThreads` 回到兩次呼叫讀完

## 3. 文件

- [x] 3.1 [after: 2.1] README 與 CHANGELOG 寫出換引數時的行為；以內容審閱確認
