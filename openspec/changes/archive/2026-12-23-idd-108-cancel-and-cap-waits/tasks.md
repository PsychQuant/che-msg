## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Cancelled calls」：`CallCancellationTests` 斷言排隊中的呼叫取消後立刻離開、後面的順序不變、已取消的呼叫不送請求也不占開始時間、進行中的取消不是網路錯誤；以 `swift test --package-path che-slack-mcp --filter CallCancellationTests` 驗證
- [x] 1.2 「Rate limit retry」：`RateLimitRetryTests` 斷言 300 秒會等、301 秒以上與超出 `Int` 的值立刻丟出且不睡；`ErrorClassificationTests` 的超大數字那一列改為 `Int.max`；以 `swift test --package-path che-slack-mcp --filter "RateLimitRetryTests|ErrorClassificationTests"` 驗證
- [x] 1.3 「Send message」與歸檔的長等待：`SendMessageSlackErrorTests` 斷言取消前後兩種結果的文字與請求數，`ArchivePartialProgressTests` 斷言 86400 秒時立刻停止並保留已寫的日檔；以 `swift test --package-path che-slack-mcp --filter "SendMessage|ArchivePartialProgress"` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1] 「Cancelled calls」：排隊、等間隔、等 `Retry-After` 與請求進行中的取消都以 `CancellationError` 結束，「Slack error classification」只收沒有取消的失敗；以 1.1 的測試與既有的 `ConcurrencyLimitTests` 驗證
- [x] 2.2 [after: 1.2] 「Rate limit retry」：最長等 300 秒，超過就帶著 Slack 給的秒數丟出，工具文字不說「重試用完」；以 1.2 與 1.3 的測試驗證
- [x] 2.3 [after: 1.3] 「Send message」：請求已送出才取消時，結果保留「訊息可能已貼出」；以 1.3 的測試驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2, 2.3] README 的錯誤表與 CHANGELOG 的 Unreleased 說明新的上限與取消行為；以內容審閱確認
