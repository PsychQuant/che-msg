## Problem

審查 #107 的修改時找到兩個行為上的缺陷：

- `~/bin` 不能寫入時（唯讀、不是目錄、或 HOME 唯讀而建不起來），wrapper 說「staging directory 不是目錄，請刪掉它」。那個目錄根本不存在，照做也沒有用，訊息也沒提到權限。
- 在 ISO8859 這類語系下，`CHE_SLACK_MCP_INSTALL_WAIT` 與 `CHE_TELEGRAM_MCP_INSTALL_WAIT` 不起作用，wrapper 仍然只等 3 秒。

## Root Cause

- `download_stage` 沒有看 `mkdir` 是否成功，只看結果「不是目錄」。
- 變數名稱用 `tr 'a-z-' 'A-Z_'` 從 plugin 名稱算出來；macOS 的 `tr` 在單位元組語系下依該語系的排序展開範圍，算出來的名稱是錯的。

## Proposed Solution

- `download_stage` 先確認 `~/bin` 是可以寫入的目錄、staging directory 建得起來；不行就回報新的狀態 41，訊息說明是 `~/bin` 不能寫入、要檢查擁有者與權限，不叫人刪目錄。原本的狀態 42 與訊息不變。
- `tr` 固定用 `LC_ALL=C`。
- 兩份 `lib/download.sh` 一起改，維持逐位元組相同。

## Non-Goals

- 不替使用者改 `~/bin` 的權限。
- 不改 pin 與 plugin 版號。

## Success Criteria

- `tests/che-slack-mcp/test-wrapper-download.sh` 與 `tests/che-telegram-mcp/test-wrapper-background-download.sh` 的新案例在修正前失敗、修正後通過，其餘測試照舊通過。

## Impact

- Affected code:
  - New: (none)
  - Modified: plugins/che-slack-mcp/lib/download.sh, plugins/che-telegram-mcp/lib/download.sh, tests/che-slack-mcp/test-wrapper-download.sh, tests/che-telegram-mcp/test-wrapper-background-download.sh, plugins/che-slack-mcp/README.md, plugins/che-slack-mcp/CHANGELOG.md, plugins/che-telegram-mcp/CHANGELOG.md, RELEASING.md
  - Removed: (none)
- Affected specs: slack-plugin-install
