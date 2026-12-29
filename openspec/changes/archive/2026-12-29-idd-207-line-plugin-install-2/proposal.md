## Why

外掛只在有 sha256 時才下載 `CheLineMCP`，所以發行時漏填或填錯，使用者就裝不到新版（#207）。發行檢查已經涵蓋 LINE 外掛，規格還沒有寫。

## What Changes

- 規格寫明 `scripts/release/check-versions.sh` 對 che-line-mcp 外掛檢查什麼，與 `slack-plugin-install` 的要求相同。程式沒有改變。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `line-plugin-install`: 新增「Release checks cover the LINE plugin's pin」

## Impact

- Affected specs: line-plugin-install
- Affected code:
  - New: (none)
  - Modified: README.md
  - Removed: (none)
