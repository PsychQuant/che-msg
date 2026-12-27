## 1. 歸檔

- [x] 1.1 An archive leaves out messages that were not sent、Content-free manifest 與 Bookmark safety：`UnsentMessagesTests` 涵蓋 Example「what a run leaves out」「the count is there only when it is not zero」「a file sent between two runs」「bookmark safety table」「a cached failed message is not archived」；以 `swift test --filter UnsentMessagesTests` 驗證，修正前失敗
- [x] 1.2 `ChatArchiver` 照 requirement 實作，1.1 通過

## 2. 匯出

- [x] 2.1 A dump leaves out messages that were not sent 與 `dump_chat_to_markdown` MCP tool：`UnsentMessagesTests` 涵蓋 Example「what a dump leaves out」「the count in the summary」「a cached failed message」；修正前失敗
- [x] 2.2 `MarkdownExporter` 與 `LocalTDLibReader` 照 requirement 實作，2.1 通過，`swift test --skip E2ETests` 全部通過

## 3. 文字

- [x] 3.1 archive-telegram end-of-run check and report：`archive-telegram` skill 回報 `unsent_messages_skipped` 並說明 `pending-message`；兩個工具的說明、README、兩份 CHANGELOG 與 `telegram-messaging` skill 寫明沒送出的訊息會略過；以 `tests/che-telegram-mcp/` 的測試與內容審閱確認
