## 1. 成對寫入

- [x] 1.1 A token and its cookie are stored as a pair：`CredentialPairTests` 檢查寫不回去但原有的一組還在時不刪除（標記 `spectra-scenario: slack-credentials / Writing back fails although the earlier pair is there / every write of one item fails`）、項目已經不是原有的值時才刪除（標記 `… / The earlier pair cannot be put back / the new token stays in place`）、讀不到時的訊息（標記 `… / The earlier pair cannot be read / an unreadable cookie stops the save`）；`AuthImportTests` 從匯入檢查同一件事。先看到失敗再改 `SlackCredentialStore`；以 `swift test --package-path che-slack-mcp --filter CredentialPairTests` 與 `--filter AuthImportTests` 驗證

## 2. auth.test 的 domain

- [x] 2.1 Clipboard import：`SlackAuthTest.domain` 只接受 ASCII 字母、數字、連字號（標記 `… / Identity comes from auth.test / which url gives a domain`）；先看到失敗再改；以 `--filter ImportIdentityTests` 驗證

## 3. 文件

- [x] 3.1 `che-slack-mcp/README.md` 與 `che-slack-mcp/CHANGELOG.md` 的 `## [Unreleased]` 列出寫入失敗的每一種結果；以內容審閱確認
