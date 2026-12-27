## 1. 測試（先寫，看到失敗）

- [x] 1.1 Work remembered between calls：`ArchiveRememberedNamesTests` 涵蓋連續停在兩則訊息、後一天的檔案寫不進去、封存進行中移除工作區的 Example，以及寄件人與提到的人的預算，以 `swift test --package-path che-slack-mcp --filter ArchiveRememberedNamesTests` 驗證
- [x] 1.2 Work remembered between calls：`ArchiveEmptyThreadTests` 涵蓋 `latest_reply` 變回來與直接擴大視窗的 Example，以 `--filter ArchiveEmptyThreadTests` 驗證
- [x] 1.3 Work remembered between calls：`ArchiveMemoryTests` 涵蓋兩個工作區、其中一個在呼叫進行中移除的 Example，與多則訊息的名字上限，以 `--filter ArchiveMemoryTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.3] Work remembered between calls：名字依訊息分開記、合併後就刪，移除工作區之前開始的呼叫不存回；以 1.1、1.3 驗證
- [x] 2.2 [after: 1.2] Work remembered between calls：列到的 `latest_reply` 或回覆進度不同時刪掉空回覆；以 1.2 驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] 工具說明、README、CHANGELOG 與程式一致；`ArchiveCancelledPageTests` 的 `insideOneMessagesNames` 斷言工具說明
