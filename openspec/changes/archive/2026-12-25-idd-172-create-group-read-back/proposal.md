## Problem

`create_group` 先建立群組，再讀回聊天室。讀回失敗時，工具只回第二個要求的錯誤，沒有說群組已經存在，也沒有給 chat id。呼叫者再試一次，就會多出一個群組（#172）。

## Root Cause

`createGroup` 對 `createNewBasicGroupChat` 之後的 `getChat` 直接 `try await`，錯誤原樣往外丟。

## Proposed Solution

讀回失敗時，`create_group` 回成功的答案：群組的 chat id，加上 `note` 說明群組已建立、不要再建一次、讀回失敗的原因。讀回成功時的答案不變。

## Non-Goals

- 回報 TDLib 沒加進去的成員（#185）。
- 建立要求本身失敗，或它的回覆讀不出來：這時沒有 chat id，仍然是錯誤。
- 答案寫不成 JSON 的情況（#102），行為不變。

## Success Criteria

- 讀回以 TDLib 錯誤、406 或 `sessionClosed` 失敗時，答案有 chat id 與 `note`；新測試在修正前失敗、修正後通過。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/CreatedGroup.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/CreatedGroupTests.swift
  - Removed: (none)
- Affected specs: telegram-all-lib（新增一條 requirement）、telegram-auth-error-reporting（修改「Every TDLib request reports TDLib's code and message」）
