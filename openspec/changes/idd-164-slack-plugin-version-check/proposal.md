## Problem

Slack wrapper 改 pin 新的 binary、che-slack-mcp plugin 版本卻沒有往上加時，`check-versions.sh --require-sha256` 照樣通過（#164）。已安裝的人只有在 plugin 版本變動時才會拿到新的 pin，所以他們會一直停在舊的 binary。

## Root Cause

che-telegram-mcp 的 plugin 版本要在 CHANGELOG 有一節，而且那一節要寫到 binary 版本；che-slack-mcp 只檢查 `plugin.json` 與 marketplace 一致。

## Proposed Solution

對 che-slack-mcp 做同一個檢查：plugin 版本的 CHANGELOG 那一節要寫到 binary 版本。`--before-build` 不檢查，那時 plugin 還 pin 著前一版。

## Non-Goals

- 不和已發布的版本比較（不查 tag 或 GitHub）。
- 不改任何版本或 pin。

## Success Criteria

- `make test-release` 通過，兩個新的 Example 都有對應的測試。
- 兩次發布之間、什麼都沒改時，檢查通過。

## Impact

- Affected code:
  - New: (none)
  - Modified: scripts/release/check-versions.sh, tests/release/test-check-versions.sh, tests/release/test-build-release.sh, RELEASING.md, plugins/che-slack-mcp/CHANGELOG.md
  - Removed: (none)
- Affected specs: slack-plugin-install
