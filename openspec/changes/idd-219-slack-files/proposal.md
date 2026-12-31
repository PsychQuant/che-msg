## Why

Slack 的檔案目前只在歸檔裡留下一行連結，工具不能列出檔案，也不能存下來（#219）。實測發現 Slack 回報的總數不能用來判斷有沒有列完，外部連結沒有檔案可下載，畫布的長度和清單寫的不同，同一個 channel 也會有同名的檔案。

## What Changes

- 新工具 `list_files`：列出整個工作區或一個 conversation 的檔案，分頁讀取。整個工作區預設不含只在私訊裡的檔案，並說明略過幾個。
- 新工具 `save_files`：把指定的檔案或全部檔案存到 `<output_dir>/<team_id>/<conversation_id>/files/`。上傳的檔案和畫布會存下來，外部連結只列出位址。
- client 新增 `files.list`、`files.info` 與檔案下載。憑證只送到 `https://files.slack.com`，不跟隨轉址。

## Non-Goals

- 上傳或刪除檔案。
- 把檔案寫進歸檔的每日檔。

## Capabilities

### New Capabilities

- `slack-files`: 列出與儲存 Slack 檔案

### Modified Capabilities

- `slack-web-client`: 檔案清單與檔案下載
- `slack-mcp-tools`: 哪些工具的結果帶 `_notice`

## Impact

- Affected specs: slack-files、slack-web-client、slack-mcp-tools
- Affected code:
  - New: che-slack-mcp/Sources/SlackWebLib/SlackListedFile.swift, che-slack-mcp/Sources/SlackWebLib/SlackFileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileArguments.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileListing.swift, che-slack-mcp/Sources/CheSlackMCPCore/ListFilesTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileToolSchemas.swift, che-slack-mcp/Sources/CheSlackMCPCore/SavedFileName.swift, che-slack-mcp/Sources/CheSlackMCPCore/SavedFilesDirectory.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaveReport.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaver.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/SaveFilesTool.swift
  - Modified: che-slack-mcp/Sources/SlackWebLib/SlackTransport.swift, che-slack-mcp/Sources/SlackWebLib/SlackWebClient.swift, che-slack-mcp/Sources/CheSlackMCPCore/SlackToolHandler.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveDirectory.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveLocation.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveLock.swift, che-slack-mcp/Sources/CheSlackMCPCore/ReadTools.swift, che-slack-mcp/Sources/CheSlackMCPCore/ToolText.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md, plugins/che-slack-mcp/README.md, plugins/che-slack-mcp/CHANGELOG.md, plugins/che-slack-mcp/.claude-plugin/plugin.json, .claude-plugin/marketplace.json, docs/msg-mcp-comparison.csv, tests/che-slack-mcp/test-plugin-layout.sh, README.md, CLAUDE.md
  - Removed: (none)
