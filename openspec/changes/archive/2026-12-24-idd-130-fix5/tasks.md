## 1. 轉傳

- [x] 1.1 forward_messages reports each message's result：`SendResultToolsTests` 涵蓋 Example「Forward ids are read or refused as a whole」，修正前失敗；以 `swift test --filter SendResultToolsTests` 驗證
- [x] 1.2 `parseForwardMessageIds` 遇到不是整數的項目就回報錯誤並指出是哪一項，`forward_messages` 改用它；1.1 通過

## 2. 命令列與文字

- [x] 2.1 `SendCommandTests` 檢查寫提示之後管線上沒有留下旗標；以 `swift test --filter SendCommandTests` 驗證
- [x] 2.2 `send` skill 與 CHANGELOG 更正；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
