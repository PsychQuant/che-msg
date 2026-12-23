## Problem

`archive_conversation_to_markdown` 偶爾會回答同一個對話的另一次封存正在執行，其實沒有。被拒絕的呼叫沒有寫入任何檔案，再呼叫一次就會成功。

## Root Cause

封存用 `flock` 鎖住對話，結束時只靠關閉 descriptor 放開。伺服器在那一刻啟動的子行程，在 `exec` 之前握有同一個 descriptor 的副本，副本還在，鎖就還在。`O_CLOEXEC` 要到 `exec` 才關掉副本。Telegram 的 `archive_chat_to_markdown` 用同樣的方式放開鎖。

## Proposed Solution

兩邊都先用 `flock(LOCK_UN)` 放開鎖，再關閉 descriptor。`LOCK_UN` 會放開這個 open file description 的鎖，不管還有幾個副本。

## Non-Goals

- 不改變正在執行的封存怎麼擋住第二次呼叫。
- 不改 `TDLibProcessLock`，它已經明確放開鎖。

## Success Criteria

- 呼叫返回之後，即使有子行程還握著鎖的 descriptor，同一個對話的下一次封存也不會被拒絕；呼叫以錯誤結束時也一樣。
- 兩個套件的 `ArchiveLockChildProcessTests` 在修正前失敗、修正後通過。

## Impact

- Affected code:
  - New: che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveLockChildProcessTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveLockChildProcessTests.swift
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveLock.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift, che-slack-mcp/CHANGELOG.md, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
- Affected specs: slack-chat-archive, telegram-chat-archive
