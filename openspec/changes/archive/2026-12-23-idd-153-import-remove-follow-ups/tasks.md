## 1. 匯入（測試先寫，先看到失敗）

- [x] 1.1 Clipboard import：`user_id` 可有可無，存入的是 `auth.test` 的；以 `ClipboardListTests` 的 `userIDIsOptional` 與 `skipsIncomplete` 驗證
- [x] 1.2 Clipboard import：憑證寫入後索引讀不到時說明問題、不建議再跑一次，寫不進去時列出兩種做法；以 `AuthImportTests` 的 `rereadFails` 與 `indexWriteFails` 驗證
- [x] 1.3 Desktop import：略過的項目的 token 也遮蔽；以 `DesktopImportTests` 的 `skippedTokenIsScrubbed` 驗證

## 2. 移除

- [x] 2.1 Workspace removal：索引沒有列出、但 Keychain 有項目的 team id 可以移除；以 `AuthRemoveTests` 的 `unlistedCredentials` 與 `unlistedThenListed` 驗證
- [x] 2.2 [after: 2.1] A token and its cookie are stored as a pair：讀不到舊項目時的訊息改成先 `auth remove`、再失敗才用 Keychain Access；以 `CredentialPairTests` 的 `unreadableEarlierItem` 驗證

## 3. 文件

- [x] 3.1 [after: 2.2] 兩份 README 與兩份 CHANGELOG；以內容審閱與 `tests/che-slack-mcp` 的腳本驗證
