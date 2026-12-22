## 1. 型別

- [x] 1.1 forward_messages reports each message's result：`ForwardResultTests` 涵蓋 Example「An object of another type is not read」，`RawAnswerTests` 涵蓋 Example「An error answer is a refusal whatever its fields hold」，`ForwardAnswerFuzzTests` 在四個層級放入錯誤的型別；以 `swift test --filter "ForwardResultTests|RawAnswerTests|ForwardAnswerFuzzTests"` 驗證，修正前失敗
- [x] 1.2 `ForwardResult` 與 `checkedRawAnswer` 核對型別；1.1 通過

## 2. 測試與文字

- [x] 2.1 `SendSettleTests` 的混合結果測試不再依賴固定睡眠與牆上時鐘；以 `swift test --filter SendSettleTests` 驗證
- [x] 2.2 README、工具說明與兩個 skill 更正；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
