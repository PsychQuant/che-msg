## 1. 讀取順序

- [x] 1.1 forward_messages reports each message's result：`ForwardResultTests` 涵蓋 Example「The type of a sending state decides how it is read」，`RawAnswerTests` 涵蓋 Example「An error answer is a refusal whatever its fields hold」，`ForwardAnswerFuzzTests` 逐筆核對預期結果；以 `swift test --filter "ForwardResultTests|RawAnswerTests|ForwardAnswerFuzzTests"` 驗證，修正前失敗
- [x] 1.2 `ForwardResult` 與 `checkedRawAnswer` 先看型別；1.1 通過
- [x] 1.3 文字與檔案訊息用 TDLib 回覆中的聊天 id 等待；以既有測試與內容審閱確認

## 2. 文字

- [x] 2.1 CLI send attaches files：requirement 寫明結束提醒在 standard error，與既有行為相同；以既有的 `SendCommandTests` 確認
- [x] 2.2 plugin 的 README、CHANGELOG 與兩個 skill 更正；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
