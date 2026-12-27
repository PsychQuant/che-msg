## Why

要把一段 Instagram 私訊完整存成文字，每次都得重新摸索：捲動方向與一般頁面相反，訊息只在看得到的時候才在頁面裡。走錯時指令照樣成功，拿到的卻是不完整的內容，而且看起來是完整的（#129）。

## What Changes

- 新的 plugin `che-archive-instagram`，內含 skill `archive-instagram`、頁面腳本 `scripts/instagram-page.js`，以及 Swift 指令列工具 `instagram-archive`（附測試，從原始碼建置）。
- 工具先讀出對話對象讓使用者確認，再從對話開頭逐段讀到最底，合併去重，寫成一份 Markdown。
- 開頭、最底或任何相鄰兩段接不上時，檔名、檔案開頭、輸出與結束碼都標明不完整。
- 輸出目錄在 `.claude` 裡，或在沒有忽略它的 git 工作樹裡時，讀取之前就拒絕。
- 只讀：不送訊息，除了捲動位置不改頁面上的任何東西。不提供 MCP server，也不發布 binary。

## Capabilities

### New Capabilities

- `instagram-archive`: 從 Safari 裡開著的 Instagram 對話讀出整段文字，寫成標明是否完整的 Markdown。

### Modified Capabilities

(none)

## Impact

- Affected specs: instagram-archive
- Affected code:
  - New: plugins/che-archive-instagram/, tests/che-archive-instagram/
  - Modified: .claude-plugin/marketplace.json, README.md, CLAUDE.md
  - Removed: (none)
