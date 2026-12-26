## 1. 轉傳回覆的規則

- [x] 1.1 forward_messages reports each message's result：`ForwardResultTests` 涵蓋 Example「An answer outside the documented format still has one entry per id」；以 `swift test --filter ForwardResultTests` 驗證
- [x] 1.2 `ForwardAnswerFuzzTests` 對列舉內的情況逐筆核對，對其他偏離只核對每個 id 一筆、順序、狀態是四種之一、只有 `null` 回報為不能轉傳；以 `swift test --filter ForwardAnswerFuzzTests` 驗證
- [x] 1.3 `ForwardResultTests` 的送出狀態測試從 `updateMessageSendSucceeded` 的 JSON 讀出結果，不直接記錄；同 1.1 的指令驗證
- [x] 1.4 `ForwardResult` 的說明文字與新的 requirement 一致；以內容審閱確認

## 2. 命令列與其他

- [x] 2.1 CLI send attaches files：`SendCommandTests` 涵蓋 Example「send keeps its exit status when standard error cannot be written」，修正前因例外失敗；提示改用會回傳錯誤的寫法後，以 `swift test --filter SendCommandTests` 驗證
- [x] 2.2 `SendSettleTests` 的混合結果測試不再和一秒的逾時競爭；以 `swift test --filter SendSettleTests` 驗證
- [x] 2.3 `che-telegram-all-mcp/CHANGELOG.md` 寫明只有還在送出的訊息回傳的是暫時 id；以內容審閱確認
