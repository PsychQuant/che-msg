## Why

`slack-all` 的匯入與移除有四個缺口（PsychQuant/che-msg#109）：

1. 索引存的 `user_id` 與 `domain` 來自瀏覽器或桌面版的資料，不是 `auth.test` 的回答。清單過期時，歸檔會把使用者自己的訊息標成別人的名字。
2. 存 token 成功、存 cookie 失敗時，新的 token 會跟舊的 cookie 放在一起，成為一組沒有通過 `auth.test` 的憑證。
3. 讀索引、改索引、寫索引分成幾步，沒有鎖。兩個 `slack-all` 同時跑，可能讓已經移除的工作區回到索引，或讓剛匯入的工作區消失。
4. `auth remove` 刪掉憑證之後讀不到索引時，叫使用者再跑一次同一個指令；再跑一次會在同一個地方失敗。

## What Changes

- 索引的 `user_id` 用 `auth.test` 回答的那一個；`domain` 用它的 `url` 的第一段，只限主機剛好是 `<一段>.slack.com` 的時候，其他主機（例如 Enterprise Grid）沿用原本的 domain。顯示名稱不變。
- 先驗證全部工作區，再開始儲存。索引放不放得下，在 `auth.test` 之前查一次，驗證之後、寫入任何憑證之前再查一次。
- 儲存一組憑證之前先讀原有的那一組。任何一個寫入失敗，就把原有的兩個值都放回去；沒有原有的一組、或放不回去，就把兩個都刪掉。結果說明是哪一種。原有的讀不到時，什麼都不寫。
- 匯入與移除從第一個寫入或刪除到寫完索引，都拿著同一個檔案鎖（`~/Library/Application Support/che-slack-mcp/workspaces.lock`）。等鎖有上限，等不到就停止，並說明什麼都沒改。
- `auth remove` 第二次讀不到索引時，說明索引的問題、憑證已刪、項目還在索引裡，不再叫使用者重跑。

## Non-Goals

- 兩個寫入之間程序被強制終止時，仍可能留下混合的一組：Keychain 沒有跨項目的交易。把兩個值存成一個項目可以解決，但要改版面與遷移，不在這裡做。
- 已經匯入的工作區要重新匯入，才會換成 `auth.test` 的身分。
- 鎖只管 `slack-all`；其他程式直接用 `security` 改索引不會被擋。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-credentials`: 索引的身分來源、放不放得下的第二次檢查、一組憑證的成對寫入、索引更新的鎖、移除時讀不到索引的訊息。

## Impact

- Affected specs: slack-credentials
- Affected code:
  - New: che-slack-mcp/Sources/SlackWebLib/SlackIndexLock.swift, che-slack-mcp/Tests/SlackWebLibTests/SlackIndexLockTests.swift, che-slack-mcp/Tests/SlackWebLibTests/CredentialPairTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/ImportIdentityTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/IndexLockingTests.swift
  - Modified: che-slack-mcp/Sources/SlackWebLib/SlackCredentialStore.swift, che-slack-mcp/Sources/SlackWebLib/SlackAuthTest.swift, che-slack-mcp/Sources/SlackAllCore/AuthImport.swift, che-slack-mcp/Sources/SlackAllCore/DesktopImport.swift, che-slack-mcp/Sources/SlackAllCore/AuthRemove.swift, che-slack-mcp/Sources/slack-all/main.swift, che-slack-mcp/Tests/SlackWebLibTests/KeychainStoreTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/AuthTestSupport.swift, che-slack-mcp/Tests/SlackAllCoreTests/AuthImportTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/ClipboardListTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/AuthRemoveStatusTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/DesktopImportTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/IndexPrecheckTests.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
