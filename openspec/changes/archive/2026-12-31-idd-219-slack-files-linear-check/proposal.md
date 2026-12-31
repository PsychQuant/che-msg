## Why

登入頁的檢查對沒有結尾的標籤要花平方時間，256 KiB 要幾分鐘，期間超過時間限制並占著鎖（#219）。

## What Changes

- 檢查逐 byte 讀一遍，時間與長度成正比。
- 寫明只看前 256 KiB。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-files`: 不是檔案的回應

## Impact

- Affected specs: slack-files
- Affected code:
  - New: che-slack-mcp/Sources/CheSlackMCPCore/SignInPage.swift
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/FileDownload.swift
  - Removed: (none)
