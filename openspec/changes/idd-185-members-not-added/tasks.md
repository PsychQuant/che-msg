## 1. 沒加進去的人

- [x] 1.1 Users that were not added to a group are reported：`MembersNotAddedTests` 涵蓋 Example「answers to adding one user」與「answers to creating a group」的每一列，並檢查 `addChatMember` 與 `createGroup` 都用到 TDLib 的名單；以 `swift test --filter MembersNotAddedTests` 驗證，修正前失敗
- [x] 1.2 `MembersNotAdded.swift`、`TDLibClient.addChatMember` 與 `TDLibClient.createGroup` 照 requirement 實作；1.1 通過，create_group reports a group it could not read back 的 `CreatedGroupTests` 不改也通過，`swift test --skip E2ETests` 全部通過

## 2. 文字

- [x] 2.1 兩個工具的說明、README、兩份 CHANGELOG 與 `telegram-messaging` skill 寫明沒加進去的人怎麼回報；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
