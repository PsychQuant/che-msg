## 1. 檔案

- [x] 1.1 Paths are checked before anything is sent：`SyncProcessCallToolTests` 的 `testFilesAreCheckedByBothSides` 讓兩邊的環境變數不同；修正前檔案被送出

## 2. 請求

- [x] 2.1 Requests are handed to the sync process：`SyncRelayCallTests` 涵蓋 Example「what the socket refuses」「one in the request and one in the call」「a text of 1,048,576 bytes」；第一個與第三個修正前失敗
- [x] 2.2 The sync process archives for the server：太長的請求列入沒有接手的情形，由 2.1 的第三個 Example 測試

## 3. 工具

- [x] 3.1 Calls handed to the sync process：`SyncProcessCallToolTests` 涵蓋 Example「a name of a later version」，並檢查 13 個工具的說明；修正前失敗
- [x] 3.2 Answers from TDLib state when TDLib is not synced：`SyncProcessCallToolTests` 涵蓋 Example「the state after the answer」；改用呼叫之前的狀態時失敗
- [x] 3.3 send_message answers after the send result：`SendSettleTests` 涵蓋 Example「cancelled while it waits and before」；修正前等到逾時
