## 1. 測試（先寫，看到失敗）

- [x] 1.1 Work remembered between calls：`ArchiveRememberedNamesTests` 涵蓋名字的 Example（提到 20 人、在第 12 個請求取消；討論串裡的回覆；改名；正常結束後清掉；另一個對話與 output_dir；移除工作區），以 `swift test --package-path che-slack-mcp --filter ArchiveRememberedNamesTests` 驗證
- [x] 1.2 Work remembered between calls：`ArchiveEmptyThreadTests` 涵蓋空討論串的 Example（29 個、在第 20 個請求取消；之後才拿到回覆的三種情況；離開視窗），以 `--filter ArchiveEmptyThreadTests` 驗證
- [x] 1.3 Work remembered between calls：`ArchiveMemoryTests` 涵蓋上限的 Example 與同時的呼叫，以 `--filter ArchiveMemoryTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.3] Archive concurrency and partial progress：停下來的那一則訊息查到的名字留給下一次；以 1.1 驗證
- [x] 2.2 [after: 1.2, 1.3] Thread replies and lookback：空的討論串在 `latest_reply` 不變時不再問；以 1.2 驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] 工具說明、README、CHANGELOG；`ArchiveCancelledPageTests` 的 `insideOneMessagesNames` 斷言工具說明，並改為「The server restarts between cancelled calls」的 Example
