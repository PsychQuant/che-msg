## Why

#116 的 `send_document`／`send_photo` 只擋 8 個目錄，同樣存放憑證的 `~/.netrc`、`~/.git-credentials`、專案裡的 `.env`、瀏覽器的 cookie 都能送出（PsychQuant/che-msg#131）。維護者決定擴充封閉清單（decision comment 7337384732）。

## What Changes

- 受保護目錄加入瀏覽器資料（`~/Library/Cookies`、`~/Library/Safari`、`~/Library/Application Support/Google/Chrome`、`~/Library/Application Support/Firefox`），`~/.config/gh` 擴大為整個 `~/.config`。
- 新增受保護檔案：`~/.netrc`、`~/.git-credentials`、`~/.npmrc`、`~/.pypirc`。
- 新增檔名規則：任何位置檔名是 `.env` 或以 `.env.` 開頭（不分大小寫）的檔案，解開 symlink 之前或之後符合都算。
- 新的拒絕原因 `protected file`，用在受保護檔案與 `.env`。
- 兩支工具的描述與 CHANGELOG 同步。

## Non-Goals

- 不改成允許清單：會擋下 Dropbox 等專案資料夾裡要交付的檔案（decision comment 7337384732）。
- 不依「性質相似」加入沒列出的位置（例如其他瀏覽器、其他工具的憑證檔）；要加就逐項列出。
- hard link 與「檢查之後換檔」仍不在防範範圍（同 #116）。

## Capabilities

### New Capabilities

### Modified Capabilities

- `telegram-file-sending`: 「Paths are checked before anything is sent」的封閉清單、比對方式與拒絕原因。

## Impact

- 程式：che-telegram-all-mcp/Sources/TelegramAllLib/SendFileCheck.swift、che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift（工具描述）。
- 測試：che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFileCheckTests.swift。
- 文件：che-telegram-all-mcp/CHANGELOG.md。
