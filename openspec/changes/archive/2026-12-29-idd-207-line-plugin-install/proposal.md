## Why

che-line-mcp 外掛只能啟動使用者自己建置的 `CheLineMCP`，從市集安裝之後無法直接使用（#207）。che-msg v0.12.0 會提供簽章並公證過的 `CheLineMCP`，外掛要像 Slack 外掛一樣，下載並核對這個檔案。

## What Changes

- 外掛的 wrapper 指定 `CheLineMCP` 的版本與 sha256。沒有安裝，或 `~/bin` 裡的版本較舊時，在背景下載。sha256 相符才安裝。
- 尚未填入 sha256 時不下載任何東西，並說明原因。
- 使用者以 `CHE_LINE_MCP_BINARY` 指定的執行檔、外掛裡的 `server/CheLineMCP` 仍然優先，用到它們時不下載。
- 較新的執行檔保留，`~/bin` 以外的執行檔不取代。
- 無法啟動時，以 JSON-RPC 錯誤回覆 `initialize`，並附上說明的網址。
- **BREAKING**：`~/bin/CheLineMCP` 排在專案自己建置的執行檔之前；不再要求執行檔的版本與外掛完全相同。
- 仍固定以 `--exports` 啟動，不接受參數，不開啟 LINE，也不要求權限。

## Capabilities

### New Capabilities

- `line-plugin-install`: che-line-mcp 外掛如何選擇、下載、核對並啟動 `CheLineMCP`

### Modified Capabilities

- `line-ax-export`: 「Register the local che-msg plugin」不再規定外掛不下載程式，改為指向 `line-plugin-install`

## Impact

- Affected specs: line-plugin-install, line-ax-export
- Affected code:
  - New: plugins/che-line-mcp/lib/download.sh, plugins/che-line-mcp/lib/startup-error.sh, plugins/che-line-mcp/CHANGELOG.md, tests/che-line-mcp/lib/line_wrapper_harness.sh, tests/che-line-mcp/test-wrapper.sh, tests/che-line-mcp/test-wrapper-checksum.sh, tests/che-line-mcp/test-wrapper-download.sh, tests/che-line-mcp/test-wrapper-version-decision.sh, tests/che-line-mcp/test-plugin-layout.sh, tests/che-line-mcp/test-plugin-layout-mutations.sh
  - Modified: plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh, plugins/che-line-mcp/README.md, plugins/che-line-mcp/.claude-plugin/plugin.json, .claude-plugin/marketplace.json, tests/che-line-mcp/test_plugin.py, che-line-mcp/README.md
  - Removed: (none)
