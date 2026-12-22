## Problem

審查指出 #104 的三個缺陷，都離線重現過：

1. 已讀訊息的姓名查詢沒有上限：一則提及 3500 人的訊息讓一次呼叫發出 3502 個請求，文件卻寫最多 1000 個。
2. 早於回顧窗口的 `after_ts`、`since_date` 範圍可能永遠呼叫不完：討論串長短不一時，每次呼叫都重讀整個範圍，剛讀完的討論串又被切斷。五個討論串（1、1、2、12、6 則回覆）、預算 10，40 次呼叫後仍未完成。
3. 寫入一頁之後，日檔或 manifest 讀寫失敗的錯誤沒有說保留了幾則、下一次會不會接著讀。

## Root Cause

- `resolveNames` 查詢所有提及的人，不看已用的請求數。
- 範圍讀到下界時就丟掉紀錄，即使還有被切斷的討論串；窗口外已讀完的討論串沒有書籤，下一次從第一則回覆重讀。
- `run(in:)` 把 `ToolFailure` 原樣拋出，沒有經過 `ArchiveInterrupted`。

## Proposed Solution

- 寄件人的姓名先查、全部查；被提及的人只查到預算加 1000 個請求為止，其餘寫成 `@<user_id>`。日檔的區塊不會重寫，所以上限不放在預算本身，免得一般的大型歸檔在邊界上永久失去姓名。
- 還有被切斷的討論串時，範圍的紀錄連同已寫到的最新 `ts` 保留；一次就讀到下界的範圍也照樣記錄。
- 檔案錯誤與其他錯誤一樣，說明寫了幾則、再呼叫會不會接著讀。
- 工具說明、README 與 CHANGELOG 寫出實際的上限，以及錯誤時哪些紀錄不會移動。

## Non-Goals

- 錯誤中斷時不記錄已讀完的續讀討論串與回顧窗口的回覆；下一次重問，不會重複寫入。

## Success Criteria

- `swift test --package-path che-slack-mcp` 全部通過，其中新測試在修改前會失敗。
- `spec-change.py links` 對這個分支回 `ok`。

## Impact

- Affected specs: slack-chat-archive
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveBudget.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveManifest.swift, che-slack-mcp/Sources/CheSlackMCPCore/DirectMessageNames.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveBudgetTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveSavedProgressTests.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
