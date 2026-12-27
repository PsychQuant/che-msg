## 1. 限流後重送

- [x] 1.1 A file held back by the rate limit is sent again、The tools wait for each file's send result、Results are reported per file：`FileSendsTests` 以模擬的時間與 TDLib 回覆涵蓋每個 Example；以 `swift test --filter FileSendsTests` 驗證，修正前失敗
- [x] 1.2 `SendResultUpdate`、`SendResultWaiter`、`FileSends`、`SendReport` 與 `sendFiles` 照 requirement 實作；1.1 通過

## 2. 標明沒送出的訊息

- [x] 2.1 Messages that were not sent are marked、`get_chat_history` line format：`SendingStateTests` 與本機快取的解碼測試涵蓋每個 Example；修正前失敗
- [x] 2.2 `messageToDict`、`LocalMessage`、`TDLibMessageDecoder` 與 `HistoryLines` 照 requirement 實作；2.1 通過，`swift test --skip E2ETests` 全部通過

## 3. 文字

- [x] 3.1 工具說明、README、CHANGELOG 與兩個 skill 寫明重送、`waited_seconds` 與 `sending_state`；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
