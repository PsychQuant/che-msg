## Why

複查發現：已刪除或被方案隱藏的檔案會讓 `complete` 永遠是 false，指定 conversation 時有檔案不聲不響消失，空的畫布副本會擋住之後的內容（#219）。

## What Changes

- 已刪除或隱藏的檔案一律列出，位置不明時只給 id、kind、mode。
- 指定 conversation 時，不屬於它的檔案列在 `undetermined_file_ids`。
- 空的畫布副本可以被之後的內容取代。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-files`: 位置不明的檔案、再次儲存、不是檔案的回應

## Impact

- Affected specs: slack-files
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/FileListing.swift, che-slack-mcp/Sources/CheSlackMCPCore/FilePlaces.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileToolSchemas.swift, che-slack-mcp/README.md, plugins/che-slack-mcp/README.md
  - Removed: (none)
