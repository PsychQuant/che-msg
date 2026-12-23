## 1. 測試（先寫，對工具說明的斷言在修改前失敗）

- [x] 1.1 Archive concurrency and partial progress：`ArchiveSavedProgressTests` 的 `fileErrorInsideFirstPage` 斷言 Example「the newest of three days cannot be written」與工具說明；以 `swift test --package-path che-slack-mcp --filter fileErrorInsideFirstPage` 驗證
- [x] 1.2 Archive concurrency and partial progress：`ArchiveCancelledPageTests` 的 `insideOneMessagesNames` 斷言 Example「a message that mentions 30 users」與工具說明；以 `--filter insideOneMessagesNames` 驗證

## 2. 文字

- [x] 2.1 [after: 1.1, 1.2] 工具說明分開檔案錯誤，並寫出名字沒查完的例外；以 1.1、1.2 驗證
- [x] 2.2 [after: 2.1] README 與 CHANGELOG 寫出同樣的兩點；以內容審閱驗證
