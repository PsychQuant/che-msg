## Why

剪貼簿匯入（`slack-all auth import`）有三處讓人做錯而且不知道錯在哪裡（PsychQuant/che-msg#103）：第一步沒有說那一行要貼在瀏覽器的 JavaScript console、不是終端機；剪貼簿不是 JSON、不是陣列、或項目不完整時印同一句話；只要一筆項目不完整，完整的項目也全部不匯入。真正的剪貼簿實作（`PasteboardClipboard`）在執行檔裡，測試碰不到。

## What Changes

- 第一步的說明寫明那一行貼在瀏覽器的 JavaScript console、不是這個終端機；只登入 Slack 桌面版的人改用 `slack-all auth import --from-desktop`。
- 第一次讀剪貼簿的失敗各有一句固定訊息：沒有文字、不是 JSON、是 JSON 但不是陣列、空陣列、沒有任何一筆完整。都不引用剪貼簿的內容。
- 不完整的項目跳過，印出筆數，以及缺的是 `id`、`domain`、`name`、`token`、`user_id` 之中的哪幾個；完整的項目照常匯入。
- 解析項目的程式與桌面版匯入共用一份。
- `PasteboardClipboard` 搬進 `SlackAllCore`，接受指定的 pasteboard，用私有的 pasteboard 測試。

## Non-Goals

- 不改 cookie 步驟、`auth.test` 驗證與儲存的順序（#109）。
- 不改桌面版匯入印出的文字。
- 真的在瀏覽器與系統剪貼簿上走一次匯入，自動測試取代不了。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-credentials`: 「Clipboard import」的第一步說明、第一次讀取的失敗訊息、不完整項目的處理。

## Impact

- Affected specs: slack-credentials
- Affected code:
  - New: che-slack-mcp/Sources/SlackAllCore/WorkspaceEntry.swift, che-slack-mcp/Sources/SlackAllCore/PasteboardClipboard.swift, che-slack-mcp/Tests/SlackAllCoreTests/ClipboardListTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/PasteboardClipboardTests.swift
  - Modified: che-slack-mcp/Sources/SlackAllCore/ClipboardImport.swift, che-slack-mcp/Sources/SlackAllCore/AuthImport.swift, che-slack-mcp/Sources/SlackAllCore/SlackLocalConfig.swift, che-slack-mcp/Sources/slack-all/main.swift, che-slack-mcp/Tests/SlackAllCoreTests/AuthImportTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/IndexPrecheckTests.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
