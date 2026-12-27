## Problem

`archive_chat_to_markdown` 與 `dump_chat_to_markdown` 把沒有送到 Telegram 的訊息（還在傳送，或傳送失敗）寫得跟已送出的一樣（#189）。還在傳送的訊息用的是暫時的 id，送出後會換掉，所以歸檔裡會留下一個多餘的區塊，`newest_message_id` 也可能是一則從未送出的訊息的 id。

## Root Cause

兩條路徑都沒有看訊息的 `sending_state`（#181 加的欄位）。

## Proposed Solution

- 歸檔與匯出都略過帶 `sending_state` 的訊息，包括從本機快取讀的，以及 `telegram-all history --dump-markdown`。
- 有略過時，歸檔的 manifest 與匯出的摘要用 `unsent_messages_skipped` 說幾則；沒有就沒有這個欄位。
- 略過的訊息裡有還在傳送的，`bookmark_safe` 就是 false，原因 `pending-message`：它送出後的 id 可能比這次最新的訊息小，書籤前進就會漏掉它。傳送失敗的不影響書籤：再送一次會拿到更新的 id。
- `archive-telegram` skill 的報告說明這個數字與這個原因。

## Non-Goals

- 改寫或刪除先前版本已經替這種訊息寫下的區塊。
- 用標記寫出沒送出的訊息。

## Success Criteria

- 新測試在修正前失敗、修正後通過：沒送出的訊息不在日檔與匯出檔裡，`newest_message_id` 不是它們的 id，兩次執行之間送出的訊息由第二次補上。

## Impact

- Affected specs: telegram-chat-archive（新增一條 requirement，修改三條），telegram-history-export（新增一條，修改一條）
- Affected code:
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/UnsentMessagesTests.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/archive-telegram/SKILL.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - Removed: (none)
