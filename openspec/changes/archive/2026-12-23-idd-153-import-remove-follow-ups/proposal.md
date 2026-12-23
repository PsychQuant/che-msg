## Problem

#103 與 #109 的審查留下 `slack-all` 匯入與移除的六個小問題（#153）：

1. plugin 的 README 說索引放不下時匯入會在 `auth.test` 之前停下，現在 `auth.test` 之後還有一次檢查。
2. 憑證寫入之後索引讀不到時，匯入建議再跑一次，而再跑一次會停在同一個錯誤。
3. 憑證已寫入、索引沒有列出那個 workspace 時，`auth remove <team id>` 回答沒有匯入，兩個項目留在 Keychain。
4. 複製的清單仍要求 `user_id`，雖然存進索引的是 `auth.test` 回答的那一個。
5. 匯入進行中讀取的人可能拿到新 token 配舊 cookie。
6. 桌面匯入只遮蔽完整 workspace 的 token，略過的不遮蔽。

## Root Cause

第 2、3 點：匯入把「再讀一次索引」與「寫索引」放在同一個錯誤處理裡；移除只看索引，不看 Keychain。第 4 點：欄位清單沒有隨 #109 改。第 6 點：桌面匯入的遮蔽只從完整的項目建立。

## Proposed Solution

- 索引讀不到與寫不進去分成兩個錯誤，前者不建議再跑一次。
- `auth remove` 的參數是 team id、索引沒有列出、而 Keychain 有（或讀不到）它的任一項目時，刪除那兩個項目。
- `user_id` 改為可有可無。
- 桌面匯入的遮蔽涵蓋略過的項目。
- 兩份 README 照實說明。

## Non-Goals

- 第 5 點不改：讀取不拿鎖，因為工具呼叫會因此等待匯入；影響只有一次呼叫回報登入失效，下一次就讀到新的一組。原因寫在 `credential(for:)` 的註解。
- 索引寫入失敗時不自動刪除剛存的憑證：寫入可能只是逾時而其實成功，重跑匯入就會列入。

## Success Criteria

- `swift test --package-path che-slack-mcp` 通過，四個新的 Example 都有對應的測試。

## Impact

- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/SlackAllCore/AuthImport.swift, che-slack-mcp/Sources/SlackAllCore/AuthRemove.swift, che-slack-mcp/Sources/SlackAllCore/ClipboardImport.swift, che-slack-mcp/Sources/SlackAllCore/DesktopImport.swift, che-slack-mcp/Sources/SlackAllCore/SlackLocalConfig.swift, che-slack-mcp/Sources/SlackAllCore/WorkspaceEntry.swift, che-slack-mcp/Sources/SlackWebLib/SlackCredentialStore.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md, plugins/che-slack-mcp/README.md, plugins/che-slack-mcp/CHANGELOG.md
  - Removed: (none)
- Affected specs: slack-credentials
