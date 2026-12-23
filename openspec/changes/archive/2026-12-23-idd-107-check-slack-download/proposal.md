## Problem

che-slack-mcp 的 wrapper 下載 `CheSlackMCP` 之後不核對內容：伺服器送來別的位元組，wrapper 照樣安裝、記錄 0.10.0 並啟動。下載在啟動路徑上，SIGTERM 要等 `curl` 結束才生效；被 SIGKILL 的啟動會在 `~/bin` 留下暫存檔；`mkdir` 鎖判定過期後接手時，兩個啟動可能同時持有鎖。兩支 Telegram wrapper 已在 #50、#56、#67 解決同樣的問題，Slack 這一支沒有。

## Root Cause

Slack 的 wrapper 有自己的一套下載程式，沒有釘住 sha256，用前景的 `curl` 與目錄鎖。che-telegram-mcp 的下載函式庫把自己的 plugin 名稱寫死在裡面，別的 plugin 不能用。

## Proposed Solution

- `lib/download.sh` 的固定名稱改由 wrapper 設定的 `DOWNLOAD_PLUGIN` 決定；che-slack-mcp 帶一份 `lib/download.sh` 與 `lib/startup-error.sh` 的副本，測試要求兩份逐位元組相同。
- Slack wrapper 在 `DESIRED_VERSION` 旁邊釘住 `SHA256_PIN_VERSION` 與 `SHA256_PIN`，直接下載該版本的固定網址，不再問 GitHub API，也拿掉 `mkdir` 鎖。
- 舊 wrapper 留下的鎖目錄與暫存檔，超過一小時才清掉。
- `check-versions.sh` 對 Slack wrapper 做同樣的 sha256 檢查；它的 pin 只能在 build 之後取得，所以 Slack plugin 的位置移出 `--before-build`，`RELEASING.md` 的步驟跟著改。

## Non-Goals

- 不改 Swift 程式，不發新的 binary，不改 `DESIRED_VERSION` 或 plugin 版號。
- 比 pin 新的已安裝版本怎麼處理是 #149。
- 兩支 Telegram wrapper 的行為不變。

## Success Criteria

- `tests/che-slack-mcp/` 與 `tests/che-telegram-mcp/` 全部通過，Telegram 的測試一個字都不改；`make test-release` 與 `make check-pins` 通過。

## Impact

- Affected code:
  - New: plugins/che-slack-mcp/lib/download.sh, plugins/che-slack-mcp/lib/startup-error.sh, tests/lib/slack_wrapper_harness.sh, tests/che-slack-mcp/test-wrapper-checksum.sh, tests/che-slack-mcp/test-wrapper-download.sh
  - Modified: plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh, plugins/che-slack-mcp/README.md, plugins/che-slack-mcp/CHANGELOG.md, plugins/che-telegram-mcp/lib/download.sh, plugins/che-telegram-mcp/lib/startup-error.sh, plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh, plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh, plugins/che-telegram-mcp/CHANGELOG.md, tests/che-slack-mcp/test-wrapper.sh, tests/che-slack-mcp/test-plugin-layout.sh, tests/che-slack-mcp/test-plugin-layout-mutations.sh, scripts/release/check-versions.sh, tests/release/test-check-versions.sh, tests/release/test-build-release.sh, Makefile, RELEASING.md, CLAUDE.md
  - Removed: (none)
- Affected specs: slack-plugin-install（新增）
