## Why

複查發現：讀不到的畫布副本會被當成空的而取代，副檔名是大寫的副本會在取代後被刪掉（#219）。

## What Changes

- 副本是否為空看檔案大小；讀不到的副本保留並說明原因。
- 副檔名比較不分大小寫，副本保留原來的名稱。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-files`: 不是檔案的回應

## Impact

- Affected specs: slack-files
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift
  - Removed: (none)
