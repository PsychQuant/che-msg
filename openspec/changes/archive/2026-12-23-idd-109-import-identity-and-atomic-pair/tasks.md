## 1. 成對寫入

- [x] 1.1 A token and its cookie are stored as a pair：`CredentialPairTests` 以記憶體 Keychain 檢查放回、刪除、放不回、讀不到四種情況（標記 `spectra-scenario: slack-credentials / Cookie write fails for a workspace that was imported before / the earlier pair is put back`、`… / Cookie write fails for a new workspace / a new pair is deleted`、`… / The earlier pair cannot be put back / every cookie write fails`、`… / The earlier pair cannot be read / an unreadable cookie stops the save`），先看到失敗再改 `SlackCredentialStore.save`；以 `swift test --package-path che-slack-mcp --filter CredentialPairTests` 驗證

## 2. 身分來自 auth.test

- [x] 2.1 Clipboard import：`SlackAuthTest.domain` 與匯入存進索引的身分（標記 `… / Identity comes from auth.test / a stale user id and domain are replaced`、`… / which url gives a domain`）；以 `--filter ImportIdentityTests` 驗證
- [x] 2.2 Keychain credential layout：全部驗證完、寫入之前再檢查一次索引放不放得下（標記 `… / Index that fits only before verification / a longer domain from auth.test no longer fits`）；以 `--filter IndexPrecheckTests` 驗證

## 3. 鎖

- [x] 3.1 One slack-all changes the stored workspaces at a time：`SlackIndexLock`（`flock`，獨立的檔案，等待有上限，路徑可指定），`SlackIndexLockTests` 檢查互斥、等待、放開、檔案權限、另一個程序；以 `--filter SlackIndexLockTests` 驗證
- [x] 3.2 匯入與移除在鎖內寫入（標記 `… / Two removals at once / a removal that starts during another one`、`… / Import and removal of the same workspace / a removal that starts between the token and the cookie`、`… / The lock stays taken / import and removal give up while the lock is held`）；以 `--filter IndexLockingTests` 驗證

## 4. 移除的訊息

- [x] 4.1 Workspace removal：第二次讀不到索引時的訊息（標記 `… / Index unreadable after the items are deleted / the index turns invalid during a removal`）；以 `--filter AuthRemoveTests` 驗證

## 5. 文件

- [x] 5.1 `che-slack-mcp/README.md` 與 `che-slack-mcp/CHANGELOG.md` 的 `## [Unreleased]` 說明新的行為；以內容審閱確認
