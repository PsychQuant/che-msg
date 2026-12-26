## 1. 轉傳回報

- [x] 1.1 forward_messages reports each message's result：`ForwardResultTests` 從原始回覆測到項目，涵蓋 Example「Unreadable forward answers are unconfirmed」「Forward result with a null entry is read per message」；以 `swift test --filter ForwardResultTests` 驗證，修正前失敗
- [x] 1.2 forward_messages reports each message's result：`ForwardAnswerFuzzTests` 以固定種子產生回覆，檢查每一筆的狀態、順序與欄位；以 `swift test --filter ForwardAnswerFuzzTests` 驗證，修正前失敗
- [x] 1.3 `ForwardResult` 分開 `null`、讀不出來與讀得到的項目；等待用回覆中的聊天 id；只有 `sent` 帶訊息欄位；1.1 與 1.2 通過

## 2. 測試與文字

- [x] 2.1 `SendFailure406Tests.testCode406DropsTheFailureMessage` 的三列都走 `SendSettle.settle` 到 `SendReport`，移除不再使用的 `immediateOutcome`；以 `swift test --filter SendFailure406Tests` 驗證
- [x] 2.2 README、CHANGELOG、工具說明與兩個 skill 照修改後的 requirement 改寫；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
