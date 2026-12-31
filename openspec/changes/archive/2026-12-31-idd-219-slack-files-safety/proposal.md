## Why

第二次獨立審查（憑證、隱私、寫入）找到幾個會用錯誤頁蓋掉好的副本、占用記憶體或寫到別處的情況（#219）。

## What Changes

- 下載要求不壓縮的內容，壓縮的回應直接拒絕。
- 依 content type 判斷回應是不是檔案；可疑的回應不會取代畫布的舊副本。
- 指定 conversation 時，Slack 沒說在那裡的檔案不列也不存。
- 檔名開頭的點加組合字元與 `-` 都處理掉。
- 每個檔案開始前與放到定位前，重新檢查目錄不是連結。
- id 只接受大寫字母與數字。
- 時間到時結束進行中的下載，該檔案算在 `left`。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-files`: 位置、檔名、再次儲存、不是檔案的回應、指定的 conversation
- `slack-web-client`: 下載的編碼

## Impact

- Affected specs: slack-files, slack-web-client
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/SlackWebLib/SlackFileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileListing.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaver.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaveReport.swift, che-slack-mcp/Sources/CheSlackMCPCore/SavedFileName.swift, che-slack-mcp/Sources/CheSlackMCPCore/SavedFilesDirectory.swift, che-slack-mcp/Sources/CheSlackMCPCore/ToolArguments.swift, che-slack-mcp/README.md, plugins/che-slack-mcp/README.md
  - Removed: (none)
