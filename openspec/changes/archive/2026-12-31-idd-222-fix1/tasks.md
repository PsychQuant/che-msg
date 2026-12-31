## 1. 測試（先寫，先看到失敗）

- [x] 1.1 Message objects say what they reply to：Example「no reply_to after a change」與「a cached reply」，以 `MessageReplyTests` 驗證
- [x] 1.2 Message objects say what they reply to：Example「both reading tools describe reply_to」，以 `CheTelegramAllMCPTests` 驗證
- [x] 1.3 Reader marks its results as coming from the local cache：Example「the line on replies」，以 `ToolRoutingTests` 驗證

## 2. 程式

- [x] 2.1 送出、編輯、轉傳、建立群組的回答不帶 `reply_to`；以 `swift test` 驗證
- [x] 2.2 本機快取附註的那一行；以 `swift test` 驗證
- [x] 2.3 讀取工具與 `format` 的說明；以 `CheTelegramAllMCPTests` 驗證
- [x] 2.4 `get_chat_history` line format：規格改寫為那個聊天自己的 `chat_id`，行為不變；以 `HistoryLinesTests` 驗證

## 3. 說明

- [x] 3.1 README、CHANGELOG 與 `telegram-messaging` skill；以 `tests/che-telegram-mcp/` 的測試驗證
