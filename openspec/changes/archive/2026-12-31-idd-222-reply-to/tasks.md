## 1. 測試（先寫，先看到失敗）

- [x] 1.1 Message objects say what they reply to：Example「what each reply carries」，以 `MessageReplyTests` 驗證
- [x] 1.2 Message objects say what they reply to：Example「a reply decoded from TDLib's own JSON」，以 `MessageReplyTests` 驗證
- [x] 1.3 Message objects say what they reply to：Example「a cached reply」與「both reading tools describe reply_to」，以 `MessageReplyTests` 與 `CheTelegramAllMCPTests` 驗證
- [x] 1.4 `get_chat_history` line format：Example「marks after the direction」與「a text that looks like a mark」，以 `HistoryLinesTests` 驗證

## 2. 程式

- [x] 2.1 訊息物件的 `reply_to`；以 `swift test` 驗證
- [x] 2.2 `format: "lines"` 的標記；以 `swift test` 驗證
- [x] 2.3 `get_chat_history` 與 `search_messages` 的說明；以 `CheTelegramAllMCPTests` 驗證

## 3. 說明

- [x] 3.1 套件的 README 與 CHANGELOG、`telegram-messaging` skill 與外掛的 CHANGELOG；以 `tests/che-telegram-mcp/` 的測試驗證
