## Why

聊天裡的訊息可以回覆前面某一則。`telegram-all` 的讀取工具沒有把這件事寫出來，讀的人不知道「這兩個」指的是哪一則（#222）。TDLib 每則訊息都帶有這項資訊。

## What Changes

- 訊息物件多一個欄位 `reply_to`：回覆哪一則（或哪一則限時動態）、在哪個聊天，以及對方選取的引用文字。
- `format: "lines"` 的方向後面緊接一個標記，例如 `in>5242880`，寫出回覆的訊息編號。標記與方向之間沒有空格，所以訊息內文仿冒不了。
- `get_chat_history` 與 `search_messages` 的說明寫出這兩件事，並寫明本機快取的回答沒有這項資訊。
- 不是回覆的訊息，兩種格式都與現在相同。

`dump_chat_to_markdown` 與 `archive_chat_to_markdown` 寫出的檔案不在這次範圍，另見 #223。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-history-export`: 新增「Message objects say what they reply to」；修改「`get_chat_history` line format」的方向

## Impact

- Affected specs: telegram-history-export
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/MessageReply.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/MessageReplyTests.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/HistoryLinesTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md, plugins/che-telegram-mcp/CHANGELOG.md
  - Removed: (none)
