## Problem

Telegram 沒有把某個人加進群組時（例如對方的隱私設定不接受邀請），`add_chat_member` 仍回 `{"ok": true}`，`create_group` 也不說少了誰（#185）。

## Root Cause

TDLib 把這種情況當成成功，並在答案裡列出沒加進去的人。`addChatMember` 丟掉整個答案，`createGroup` 只用了 `chatId`。

## Proposed Solution

- `add_chat_member`：TDLib 列出沒加進去的人時回錯誤，寫明使用者 id、聊天室 id；TDLib 說 Telegram Premium 可以加進去時也寫明。
- `create_group`：群組已經存在，仍回成功的答案，並在 `not_added` 列出沒加進去的人（id，以及 Telegram Premium 是否可以加進去）。讀回失敗而只有 `id` 與 `note` 的答案（#172）也一樣有 `not_added`。每個人都加進去時，答案不變。

## Non-Goals

- 替代的做法，例如傳邀請連結給對方；因此也不回報 TDLib 的 `premiumRequiredToSendMessages`（傳邀請連結要不要 Premium）。
- 猜測沒加進去的原因：TDLib 沒有給。

## Success Criteria

- TDLib 的名單有人時，`add_chat_member` 是錯誤，`create_group` 的答案有 `not_added`；新測試在修正前失敗、修正後通過。

## Impact

- Affected specs: telegram-all-lib（新增一條 requirement，修改「create_group reports a group it could not read back」）
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/MembersNotAdded.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/MembersNotAddedTests.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - Removed: (none)
