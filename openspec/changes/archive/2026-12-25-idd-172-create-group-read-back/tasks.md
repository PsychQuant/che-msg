## 1. 讀回失敗的答案

- [x] 1.1 create_group reports a group it could not read back：`CreatedGroupTests` 涵蓋 Example「read-back results」的每一列，並檢查 `createGroup` 的讀回要求經過 `CreatedGroup.fields`；以 `swift test --filter CreatedGroupTests` 驗證，修正前失敗
- [x] 1.2 `CreatedGroup.fields` 與 `TDLibClient.createGroup` 照 requirement 實作；1.1 通過，`swift test --skip E2ETests` 全部通過

## 2. 文字

- [x] 2.1 Every TDLib request reports TDLib's code and message：README、CHANGELOG 與 `telegram-messaging` skill 寫明 `create_group` 讀回失敗時的答案；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
