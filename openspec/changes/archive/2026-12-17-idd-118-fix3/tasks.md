## 1. 測試

- [x] 1.1 Reader answers five tools with the TDLib-mode JSON fields：`LocalReaderContentTypeTests.testAOneEmojiTextStaysText`（標記 `spec-example: telegram-local-reader / a one-emoji text stays text`）解碼一筆文字為 `👍` 的記錄，斷言 `type` 是 `text`、`text` 是 `👍`、沒有 `content_type`；行為早已如此，測試是補上的；以 `swift test --filter LocalReaderContentTypeTests` 驗證
- [x] 1.2 `testEveryInternalContentTypeHasItsTypeAndName` 對具名類型直接斷言物件沒有 `content_type` 這個鍵，不經過轉型；以同一個指令驗證

## 2. 文字

- [x] 2.1 README 與 CHANGELOG 照修改後的 requirement 改寫；以 `grep -n "when the cached record can be decoded\|until a run through TDLib upgrades them" che-telegram-all-mcp/README.md che-telegram-all-mcp/CHANGELOG.md` 沒有結果與內容審閱確認
