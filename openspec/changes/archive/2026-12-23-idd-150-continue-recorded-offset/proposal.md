## Problem

`archive_chat_to_markdown` 不帶 `utc_offset` 時用伺服器當下的 offset，而聊天既有的日檔是別的 offset 時會拒絕呼叫。在有日光節約時間的地方，夏天開始的歸檔整個冬天都會被拒絕，除非每次都帶原本的 offset（PsychQuant/che-msg#150）。離線重現：日檔記錄 `+02:00`、伺服器在 `+01:00` 時不帶 `utc_offset`，呼叫被拒絕。Slack 歸檔的同樣問題是 #110。

## Root Cause

`parseArchiveChatArgs` 在解析參數時就把預設值填成伺服器的 offset，`ArchiveDayFile.checkOffsets` 因此分不出它是使用者給的還是預設的。`since_date` 也用這個 offset 換算。

## Proposed Solution

請求多記一件事：offset 是不是預設的。預設時，`ChatArchiver` 取得歸檔鎖之後先讀日檔記錄的 offset，有就改用它，`since_date` 的起點跟著移到那個 offset 的午夜；沒有日檔才用伺服器的。日檔記錄的 offset 不一致時沒有一個可以接續，拒絕並寫出兩個檔名。

## Non-Goals

- 給了不同的 `utc_offset` 照舊拒絕，不轉換既有日檔，也不改寫既有日檔。
- manifest 不加 `utc_offset` 欄位：用的 offset 在每個日檔的 frontmatter 裡。
- `archive-telegram` skill 每次都帶索引記錄的 offset，不受影響，不改。

## Success Criteria

- `swift test --package-path che-telegram-all-mcp --skip E2ETests` 全部通過，其中 `ArchiveOffsetTests` 在修改前會失敗。
- `spec-change.py links` 對這個分支回 `ok`。

## Impact

- Affected specs: telegram-chat-archive
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveDayFile.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ArchiveToolArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ArchiveToolTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveOffsetTests.swift
  - Removed: (none)
