## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Slack archive tool parameters」：`ArchiveLocationTests` 斷言 `.claude` 是最後一層、中間一層、大小寫不同、在 symlink 後面時都拒絕，不呼叫 Slack、不建立任何東西，名稱只是相近的目錄照常寫；`.git` 是目錄、是檔案、不存在時的 `warning`，提早停下的結果也有；以 `swift test --package-path che-slack-mcp --filter ArchiveLocationTests` 驗證
- [x] 1.2 「Message text is marked as data」：`MessageNoticeTests` 斷言九個工具裡只有三個的結果與說明帶標示，而且標示排在最前面；以 `--filter MessageNoticeTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1] 「Slack archive tool parameters」：`preflight` 先檢查 `.claude`，歸檔成功或提早停下的結果帶 git 工作樹的 `warning`；以 1.1 的測試與既有的歸檔測試（`--filter Archive`）驗證
- [x] 2.2 [after: 1.2] 「Message text is marked as data」：三個工具的結果加 `_notice`，說明加同一句；以 1.2 的測試與三個工具既有的測試驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] che-slack-mcp README 與 CHANGELOG 說明新行為；plugin README 的 Risks、Permissions 與 Archiving 說明預先核准讀取的意思，只寫對目前釘選的 binary 也成立的事；以內容審閱與 `tests/che-slack-mcp/*.sh` 驗證
