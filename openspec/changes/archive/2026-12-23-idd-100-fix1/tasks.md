## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「`get_chat_history` line format」：`HistoryLinesTests` 斷言 Example「names that imitate」「every line gives back its sender and its body」（500 組、種子 100）與改過的「display names」；以 `swift test --package-path che-telegram-all-mcp --filter HistoryLinesTests` 驗證
- [x] 1.2 「TDLib-mode search falls back to known private chats」：`ChatNameMatchTests` 斷言 Example「the last chat of the main list fills the limit」「the archive list is not available」；以 `--filter ChatNameMatchTests` 驗證
- [x] 1.3 「TDLib-mode search falls back to known private chats」：`SyncNoteTests` 斷言 Example「order of the content items」「what the description says」；以 `--filter SyncNoteTests` 驗證
- [x] 1.4 TDLib 模式的接線：`ChatNameMatchTests` 以 TDLib 的 `ChatList`、`ChatType`、`User` 測純函式，`HistoryLinesTests` 檢查 `senderContext` 的完整參數列；以三個改錯的版本各自讓測試失敗驗證

## 2. 實作

- [x] 2.1 [after: 1.1] 「`get_chat_history` line format」：名字跳脫冒號，可能被看成別人的名字加上 id；以 1.1 驗證
- [x] 2.2 [after: 1.2, 1.3] 「TDLib-mode search falls back to known private chats」：補比對有時限、湊滿就停、未完成時說明，工具說明寫出界線；以 1.2、1.3 驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] README 與 CHANGELOG 寫出新行為，比例改為三分之一到二分之一；以內容審閱驗證
