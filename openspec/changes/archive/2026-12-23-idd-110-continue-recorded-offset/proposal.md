## Problem

`archive_conversation_to_markdown` 不帶 `utc_offset` 時用伺服器當下的 offset，而對話既有的日檔是別的 offset 時會拒絕呼叫。在有日光節約時間的地方，夏天開始的歸檔整個冬天都會被拒絕，除非每次都帶原本的 offset。離線重現：第一次在 `+02:00`、第二次在 `+01:00` 不帶 `utc_offset`，第二次失敗。

## Root Cause

`SlackToolHandler.archiveRequest` 在解析參數時就決定 offset，那時還不知道 workspace，也就不知道要寫進哪個目錄；預設值與使用者給的值因此被 `ArchiveDirectory.preflight` 當成同一回事。`since_date` 也用這個 offset 換算，所以同一個日期在換季後是另一個下界，未完成的範圍接不上。

## Proposed Solution

參數分兩步：先檢查格式，`utc_offset` 保留「有沒有給」，`since_date` 只確認是真的日期；知道目錄之後，由 `preflight` 依序取使用者給的、日檔記錄的、伺服器的 offset，再換算 `since_date`。取得歸檔鎖之後再做一次，因為另一次執行可能剛寫了第一批日檔。

## Non-Goals

- manifest 不加欄位：沒有日檔時沒有東西會衝突，用伺服器的 offset。
- 給了不同的 `utc_offset` 照舊拒絕，不轉換既有日檔。
- Telegram 歸檔的同樣行為是 #150。

## Success Criteria

- `swift test --package-path che-slack-mcp` 全部通過，其中 `ArchiveOffsetTests` 在修改前會失敗。
- `spec-change.py links` 對這個分支回 `ok`。

## Impact

- Affected specs: slack-chat-archive
- Affected code:
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveArguments.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveDirectory.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/SlackToolHandler.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - New: che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveOffsetTests.swift
  - Removed: (none)
