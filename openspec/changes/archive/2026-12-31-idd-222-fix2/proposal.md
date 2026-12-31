## Why

第二輪審查發現：命令列程式 `telegram-all history`、`search`、`chats` 的 JSON 也帶 `reply_to`。這是想要的，但規格沒有寫，而且字面上禁止了它（#222）。另有幾句說明不準確。

## What Changes

- 規格寫出每一個帶 `reply_to` 的輸出，包含三個命令；`telegram-all send` 不帶。行為不變，另加測試。
- 工具說明用獨立的一句寫明本機快取的回答不帶 `reply_to`，`get_chats` 與 `search_chats` 也寫。
- 行格式的規格寫明聊天的 id 會出現在哪裡。行為不變。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-history-export`: 修改「Message objects say what they reply to」與「`get_chat_history` line format」

## Impact

- Affected specs: telegram-history-export
- Affected code:
  - New: (none)
  - Modified: che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/MessageReplyTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - Removed: (none)
