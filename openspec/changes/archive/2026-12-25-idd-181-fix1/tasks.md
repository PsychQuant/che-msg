## 1. 重送

- [x] 1.1 A file held back by the rate limit is sent again：`FileSendsTests` 涵蓋相簿不拆開、等待的組照順序、時間內的結果都回報，修正前失敗；以 `swift test --filter FileSendsTests` 驗證
- [x] 1.2 `FileSends` 照 requirement 修改；1.1 通過

## 2. 紀錄與文字

- [x] 2.1 Messages that were not sent are marked、`get_chat_history` line format：`HistoryLinesTests` 與 `SendingStateTests` 涵蓋新增的情形；`HistoryLines` 照 requirement 修改
- [x] 2.2 Files are sent in groups of at most ten、Reader answers five tools with the TDLib-mode JSON fields：工具說明、README、CHANGELOG 與兩個 skill 與規格一致；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
