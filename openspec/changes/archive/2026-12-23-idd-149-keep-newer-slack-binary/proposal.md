## Problem

che-slack-mcp 的 wrapper 只要 `~/bin/.CheSlackMCP.version` 與自己的 `DESIRED_VERSION` 不同就下載，不看哪一個比較新。更新 plugin 之後，還在跑舊 plugin 的 session 會把較新的 `CheSlackMCP` 換回舊版，下一個新 plugin 的 session 再下載一次新版。che-telegram-mcp 的兩支 wrapper 有過同樣的問題，#83 已改。

## Root Cause

決定要不要下載的條件是字串不相等。`lib/download.sh` 在搬動檔案之前已經會保留較新的版本（#107 帶進來的），但 wrapper 仍然宣告並啟動一次下載。

## Proposed Solution

條件改用 `lib/download.sh` 的 `version_at_least`，與 Telegram 的 wrapper 相同：已安裝的版本不比 pin 舊就不下載；紀錄不見或不是 x.y.z 時照樣下載，並在 stderr 說明原因。

## Non-Goals

- 不改 `lib/download.sh`、pin 與 plugin 版號。
- 已經用 plugin 0.1.1 以前版本啟動的 session 執行的是舊 wrapper，這裡改不到；README 說明要重新啟動。

## Success Criteria

- `tests/che-slack-mcp/test-wrapper-version-decision.sh` 通過：較新與相同的版本不啟動下載，較舊、缺少或無法解讀的紀錄會下載，下載期間裝上的較新版本留著。

## Impact

- Affected code:
  - New: tests/che-slack-mcp/test-wrapper-version-decision.sh
  - Modified: plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh, plugins/che-slack-mcp/README.md, plugins/che-slack-mcp/CHANGELOG.md
  - Removed: (none)
- Affected specs: slack-plugin-install
