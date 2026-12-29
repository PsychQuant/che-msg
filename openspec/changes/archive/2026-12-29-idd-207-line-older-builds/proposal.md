## Why

審查 LINE 外掛的啟動程式時發現（#207）：`~/bin` 以外的舊執行檔會一直被使用，不下載新版，也不說明。macOS 14 以下仍會下載並啟動不能執行的檔案。`~/bin/CheLineMCP` 是資料夾時，以狀態碼 126 結束，沒有回覆。

## What Changes

- `~/bin` 以外的執行檔比外掛指定的版本舊時，這次仍啟動它，同時把指定的版本下載到 `~/bin`，下次啟動使用。
- macOS 14 以下不啟動、不下載，回覆原因。
- `~/bin/CheLineMCP` 不是檔案時，回覆原因並以 1 結束。
- 規格寫明沒有 `jq` 1.7 以上時，回覆的 id 是 null。程式原本就這樣做。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `line-plugin-install`: 以「A build outside the install directory is started and never replaced」取代「Binaries outside the install directory are used as they are」；新增 macOS 版本與「不是檔案」兩項要求；修改選定的執行檔與第一個請求兩項要求

## Impact

- Affected specs: line-plugin-install
- Affected code:
  - New: (none)
  - Modified: plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh, plugins/che-line-mcp/README.md, plugins/che-line-mcp/CHANGELOG.md, tests/che-line-mcp/lib/line_wrapper_harness.sh, tests/che-line-mcp/test-wrapper.sh, tests/che-line-mcp/test-wrapper-checksum.sh, tests/che-line-mcp/test-wrapper-version-decision.sh
  - Removed: (none)
