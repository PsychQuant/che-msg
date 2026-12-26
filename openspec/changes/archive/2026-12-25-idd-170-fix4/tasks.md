## 1. 回到原本的聊天室

- [x] 1.1 Switch to one named chat and restore：`ChatNameTests` 涵蓋 Example「A message arrives during the capture」，修正前失敗；以 `swift test --filter ChatNameTests` 驗證
- [x] 1.2 `ChatControls.checkedCell` 與 `AXChatNavigator.select` 照 requirement 修改；1.1 通過
- [x] 1.3 Read a chat name from LINE 26.7 labels 與 README 寫明「N人」在最後訊息裡時的限制；以內容審閱確認
