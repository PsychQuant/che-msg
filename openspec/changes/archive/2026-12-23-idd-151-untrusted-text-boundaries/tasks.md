## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Archive tool parameters」：`ArchiveToolTests` 斷言 `.claude` 是最後一層、中間一層、大小寫不同、在 `output_dir` 或 `<chat_id>` 的 symlink 後面時兩個工具都拒絕，不讀訊息、不建立任何東西，名稱只是相近的目錄照常寫；以 `swift test --package-path che-telegram-all-mcp --filter ArchiveToolTests` 驗證
- [x] 1.2 「Archive tool parameters」與「Single message media download tool」：`ArchiveLocationTests` 斷言 `.git` 是目錄、是檔案、不存在時的 `warning`，提早停下與本機快取的結果也有；以 `--filter ArchiveLocationTests` 驗證
- [x] 1.3 「Message text is marked as data」：`MessageNoticeTests` 斷言所有工具裡只有五個的結果與說明帶標示、標示排在最後，`ToolRoutingTests` 斷言伺服器真的附上；以 `--filter 'MessageNoticeTests|ToolRoutingTests'` 驗證
- [x] 1.4 「Answers from TDLib state when TDLib is not synced」與「Reader marks its results as coming from the local cache」：既有的兩張 Example 表各有帶標記的測試；以 `--filter 'SyncNoteTests|ToolRoutingTests'` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.2] 「Archive tool parameters」與「Single message media download tool」：解析參數時檢查 `.claude`，歸檔與下載的結果帶 git 工作樹的 `warning`；以 1.1、1.2 與既有的歸檔測試驗證
- [x] 2.2 [after: 1.3] 「Message text is marked as data」：五個工具的結果加標示，說明加同一句；以 1.3 與 1.4 驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] che-telegram-all-mcp README 與 CHANGELOG 說明新行為；plugin README 說明預先核准讀取的意思與 `.claude`，`archive-telegram` skill 說明 `warning` 不必處理；以內容審閱與 `tests/che-telegram-mcp/*.sh` 驗證
