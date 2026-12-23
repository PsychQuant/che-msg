## Problem

`che-telegram-mcp` 一次裝兩個 server。說明文件、每次開 session 印出的提示與 skill 都教人用 `disabledMcpjsonServers` 關掉不用的那一個。實測（Claude Code 2.1.357）這個設定對 plugin 的 server 沒有作用，兩個都照樣啟動；只用 bot 的人也因此會下載 TDLib binary。

## Root Cause

`disabledMcpjsonServers` 管的是專案 `.mcp.json` 裡的 server，不管 plugin 附的 server。

## Proposed Solution

改寫成實測有效的兩種做法，名稱都寫全名（`plugin:che-telegram-mcp:<server>`）：

- 所有專案：`~/.claude/settings.json` 的 `deniedMcpServers`。只用 bot 的人在安裝之前就寫好，`telegram-all` 從不啟動，也就不會下載。
- 目前的專案：`/mcp` 面板。

## Non-Goals

- SessionStart 的檢查仍然兩個 server 都看，不讀這些設定。
- 舊版本的變更紀錄不改。

## Success Criteria

- `bash tests/che-telegram-mcp/test-switch-off-advice.sh` 通過，在修正前的檔案上會失敗。

## Impact

- Affected specs: telegram-plugin-setup
- Affected code:
  - Modified: plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/hooks/check-mcp.sh, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md, plugins/che-telegram-mcp/CHANGELOG.md
  - New: tests/che-telegram-mcp/test-switch-off-advice.sh
  - Removed: (none)
