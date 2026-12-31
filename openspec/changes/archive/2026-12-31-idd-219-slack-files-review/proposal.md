## Why

安全審查找到兩個缺口（#219）。第一，`channels` 欄位裡的 id 不在使用者的 conversation 清單時，程式把它當成 channel。群組私訊可能就在那裡，而清單不含已封存的 conversation，也可能沒列完，所以私訊的檔案會在沒有要求時列出來。第二，存下來的檔案沒有 macOS 的隔離屬性，打開 app 或 script 時系統不會檢查。

## What Changes

- 只有 Slack 明說是 channel 的 id 才算 channel。清單裡沒有的 id 用 `conversations.info` 查，每個 id 一次，每次呼叫最多 100 個。
- 仍然不能確定的檔案不列出、也不隨 `all` 儲存，另外計數並給檔案 id。原本會列出並標上 `place_unknown`，這個欄位移除。
- 上傳的檔案和畫布在就位之前先標上 `com.apple.quarantine`；標不上就不存，並回報那個檔案。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-files`: 檔案屬於哪裡的判斷、不能確定時的處理、隔離屬性

## Impact

- Affected specs: slack-files
- Affected code:
  - New: che-slack-mcp/Sources/CheSlackMCPCore/FilePlaces.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/FilePlaceTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/SaveFilesQuarantineTests.swift
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/FileListing.swift, che-slack-mcp/Sources/CheSlackMCPCore/ListFilesTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaver.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaveReport.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/SavedFilesDirectory.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileToolSchemas.swift, che-slack-mcp/Sources/CheSlackMCPCore/SlackToolHandler.swift, che-slack-mcp/Sources/SlackWebLib/SlackReadModels.swift, che-slack-mcp/Sources/SlackWebLib/SlackReadMethods.swift, che-slack-mcp/README.md, plugins/che-slack-mcp/README.md
  - Removed: (none)
