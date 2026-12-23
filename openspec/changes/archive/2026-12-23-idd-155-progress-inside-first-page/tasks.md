## 1. 中途停下時留下進度（測試先看到失敗）

- [x] 1.1 Archive concurrency and partial progress：訊息讀到就查名字，取消後不送請求也能寫入；以 `ArchiveCancelledPageTests` 的 `firstPage` 與 `alwaysCancelled` 驗證
- [x] 1.2 [after: 1.1] Thread replies and lookback：停下之前寫入的回覆都記錄，停在討論串中間時記為未讀完；以 `ArchiveCancelledPageTests` 的 `insideOneThread`、`ArchiveSavedProgressTests` 的 `errorInsideWindow`、`ArchivePartialProgressTests` 的 `replyBookmarkOfWrittenThread` 驗證
- [x] 1.3 [after: 1.1] Archive request budget：請求數與原來相同；以 `ArchiveBudgetTests` 既有的次數驗證

## 2. 文件

- [x] 2.1 [after: 1.2] 工具說明、README、CHANGELOG；以內容審閱驗證
