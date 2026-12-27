## 1. 同步程序

- [x] 1.1 Two archive requests are handed to the sync process：`SyncRelayTests` 與 `SyncProcessRelayTests` 涵蓋 Example「an archive that ends with an error as soon as it is cancelled」「the request of before still runs」；照設計「先結束連線，再取消請求」與「舊的 relay 留到它的請求結束」實作；修正前失敗
- [x] 1.2 The state file says how the sync process is doing：`SyncProcessTests` 涵蓋 Example「a connection that was up」；修正前失敗
- [x] 1.3 等待登入而關閉 TDLib 的期間收到結束訊號，紀錄寫成 `stopped`：`SyncProcessTests` 的 `testAnEndDuringTheCloseForALoginIsRecordedAsStopped`；修正前失敗

## 2. 安裝與狀態

- [x] 2.1 The sync process runs as a launchd user agent：`SyncAgentTests` 與 `SyncAgentStatusTests` 涵蓋 Example「one that was changed」「what is said of it」「whether launchd has the job」；修正前失敗
- [x] 2.2 安裝在登入檢查之後再看一次屬性清單，放回原來的 agent 時不重寫完整的檔案：`SyncAgentTests` 的 `testAFileThatAppearsDuringTheLoginCheckLeavesTheAgentRunning` 與 `testAnEarlierAgentThatIsStillThereIsLoadedWithoutWritingIt`；修正前失敗

## 3. 歸檔

- [x] 3.1 A cancelled archive writes no further file：`ArchiveCancellationTests` 涵蓋 Example「cancelled while a file is prepared」；修正前失敗
