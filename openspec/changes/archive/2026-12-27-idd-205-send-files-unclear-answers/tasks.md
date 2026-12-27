## 1. 送出

- [x] 1.1 A file is failed only when it was not sent：`FileSendsTests` 涵蓋不清楚的答案、不清楚的重送與取消，修正前失敗；以 `swift test --filter FileSendsTests` 驗證
- [x] 1.2 A request the rate limit refused is made again、A file held back by the rate limit is sent again：`FileSendsTests` 涵蓋請求被拒之後的等待、次數、時間與重送的請求被拒，修正前失敗
- [x] 1.3 Results are reported per file：`FileSends.send` 與 `SendReport.stopped` 照 requirement 實作，`sendFiles` 改用它；1.1 與 1.2 通過

## 2. 圖片

- [x] 2.1 send_photo accepts only images：`SendPlanTests` 涵蓋斷掉的檔案、全透明與全黑的圖、大圖，修正前失敗；`ImageProbe` 照 requirement 修改後通過

## 3. 文字

- [x] 3.1 工具說明、README、兩份 CHANGELOG 與 `send` skill 與規格一致；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
