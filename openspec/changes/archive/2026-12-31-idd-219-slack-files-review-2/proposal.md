## Why

獨立審查找到八個地方，檔案清單或結果會說得比實際完整，或同一個檔案存兩次（#219）。

## What Changes

- 一頁只有看過的檔案時，若 Slack 說後面還有頁就繼續讀。
- 向 Slack 要因方案限制而隱藏的檔案，列為 `hidden`。
- `complete` 有定義，另有 `cannot_be_saved` 計算這個工具不能存的檔案。
- `file_access` 的檔案用 `files.info` 問一次。
- 畫布不再因為內文的字被當成登入頁，只看密碼欄位與表單位址；其他表單或 script 由 `auth.test` 決定。
- 目錄依 conversation 的實際種類決定，不依欄位。
- 同一個 team 底下已有的副本，不論在哪個 conversation，都算已存。
- 還沒存的檔案先處理，說明文字寫明哪些情況 `complete` 會一直是 false，以及時間從讀完清單起算。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-files`: 列出、儲存、位置、再次儲存、登入頁的判斷
- `slack-web-client`: 清單的結尾、隱藏的檔案

## Impact

- Affected specs: slack-files, slack-web-client
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/SlackWebLib/SlackListedFile.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileListing.swift, che-slack-mcp/Sources/CheSlackMCPCore/FilePlaces.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaver.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileSaveReport.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift, che-slack-mcp/Sources/CheSlackMCPCore/FileToolSchemas.swift, che-slack-mcp/README.md, plugins/che-slack-mcp/README.md
  - Removed: (none)
