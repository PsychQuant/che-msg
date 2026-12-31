## Why

第一輪審查發現：轉傳與編輯的回答也帶了 `reply_to`。轉傳時裡面可能是送出後就不存在的暫時編號；編輯時可能帶出別人被引用的文字，而那個回答沒有標明「這是資料」。本機快取的回答不顯示回覆，回答本身卻沒說（#222）。

## What Changes

- 只有讀取的工具帶 `reply_to`；`send_message`、`edit_message`、`forward_messages`、`create_group` 的回答不帶。
- 本機快取的附註多一行，說明裡面的訊息可能是回覆。
- 讀取工具與 `format` 的說明寫出 `reply_to` 與標記的每一種形式。
- 行格式的規格改成：不含那個聊天自己的 `chat_id`（標記可以帶另一個聊天的）。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-history-export`: 修改「Message objects say what they reply to」與「`get_chat_history` line format」
- `telegram-local-reader`: 修改「Reader marks its results as coming from the local cache」

## Impact

- Affected specs: telegram-history-export, telegram-local-reader
- Affected code:
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/TDLibMessageJSON.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalMessage.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/MessageReplyTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendingStateTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/UnmappedMessageContentTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/CheTelegramAllMCPTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - Removed: (none)
