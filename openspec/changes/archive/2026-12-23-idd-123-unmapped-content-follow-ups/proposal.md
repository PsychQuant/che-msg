## Why

#117 讓 TDLib 模式裡 `type` 為 `other` 的訊息帶 `content_type` 與七種內容的欄位。驗證時留下七個小問題（PsychQuant/che-msg#123）：名稱讀不到時會印出內容本身、還在滾動的骰子回報 `value: 0`、`download_message_media` 的錯誤文字對帶檔案的未對應類型不成立、工具說明沒提到 `content_type`、內容欄位可以蓋掉訊息層欄位，另外兩處是文件用字。這些欄位都還沒發布，現在改不影響任何人。

## What Changes

- `tdlibConstructorName` 只回傳識別字形狀的名稱（ASCII 小寫字母開頭，其餘是 ASCII 字母與數字），而且只讀 enum 的 case 名稱；其他情況回 `unknown`，不印出值的內容。
- 骰子的 `value` 為 0（TDLib 表示還沒有最終結果）時不寫這個欄位，與 `contact_user_id`、`pinned_message_id` 的 0 相同。
- `download_message_media` 在沒有可下載檔案時說「no media file this tool downloads」，有沒有類型名稱兩種寫法都改。
- 內容欄位與訊息層欄位（`id`、`chat_id`、`date`、`sender`、`is_outgoing`）同名時，保留訊息層的值。
- `get_chat_history` 與 `search_messages` 的工具說明各加一句，說明 `content_type`。
- README：拿掉「`get_user` 可能回傳電話」那半句；骰子的 `value` 註明何時才有。CHANGELOG：錯誤文字那一條標成 Behavior change。

## Non-Goals

- 不為更多種內容加欄位，不下載未對應類型的檔案（#102）。
- 不改快取讀取器的輸出；12 種沒有 `content_type` 的內部類型是 #137。
- 不改 dump 與歸檔的標籤（#122）。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-history-export`：新增 requirement，規定 `other` 訊息的 `content_type` 與欄位。
- `telegram-chat-archive`：`download_message_media` 沒有檔案時的錯誤文字。

## Impact

- Affected specs: telegram-history-export, telegram-chat-archive
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/UnmappedMessageContent.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveMedia.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: (none)
  - Removed: (none)
