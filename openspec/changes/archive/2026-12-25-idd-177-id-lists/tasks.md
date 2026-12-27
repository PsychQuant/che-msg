## 1. 讀清單

- [x] 1.1 A list of ids is read or refused as a whole：`IdListArgTests` 涵蓋 Example「id lists」的每一列，並檢查三個工具在送出要求之前用這個讀法；以 `swift test --filter IdListArgTests` 驗證，修正前失敗
- [x] 1.2 `requiredInt64List` 取代 `int64ArrayArg` 與 `parseForwardMessageIds`；1.1 通過，`swift test --skip E2ETests` 全部通過

## 2. 文字

- [x] 2.1 README 與 CHANGELOG 寫明清單有一項讀不出來時整個呼叫被拒絕；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
