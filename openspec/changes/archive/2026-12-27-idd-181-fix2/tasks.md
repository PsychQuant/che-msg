## 1. 重傳

- [x] 1.1 A file held back by the rate limit is sent again：`FileSendsTests` 涵蓋新增的 Example，修正前失敗
- [x] 1.2 `FileSends`、`SendResultWaiter` 與 `sendFiles` 照 requirement 修改；以 `swift test --skip E2ETests` 驗證
