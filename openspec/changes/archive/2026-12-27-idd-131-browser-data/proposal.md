## Why

`idd-131-protected-paths` 的封閉清單只有 Chrome 與 Firefox，Safari 也只列了 `~/Library/Safari`。新版 macOS 的 Safari 把 cookie 放在自己的 container，其他瀏覽器的資料也都能送出（PsychQuant/che-msg#131）。維護者在 2026-12-27 決定把下列位置逐項加進封閉清單。

## What Changes

- 受保護目錄加入七項，各自是一個項目：`~/Library/Containers/com.apple.Safari`、`~/Library/Application Support/BraveSoftware`、`~/Library/Application Support/Microsoft Edge`、`~/Library/Application Support/Arc`、`~/Library/Application Support/Chromium`、`~/Library/Application Support/Vivaldi`、`~/Library/Application Support/com.operasoftware.Opera`。
- 比對方式與拒絕原因不變（`in a protected directory`）。
- README 的 Security Notes 列出完整清單，CHANGELOG 同步。工具描述已經寫 browser data directories，不必改。

## Non-Goals

- 不依「性質相似」加入沒列出的位置：同一瀏覽器的其他版本（例如 `Microsoft Edge Beta`、`Vivaldi Snapshot`）、其他 app 的 container、`~/Library/Caches`，都不在清單上。
- `XDG_CONFIG_HOME` 在審查時提過，還沒有決定，不處理。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-file-sending`: 「Paths are checked before anything is sent」的受保護目錄清單。

## Impact

- Affected specs: telegram-file-sending
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/SendFileCheck.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFileCheckTests.swift, che-telegram-all-mcp/CHANGELOG.md, che-telegram-all-mcp/README.md
  - Removed: (none)
