## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Slack archive tool parameters」：`ArchiveOffsetTests` 斷言換季後照日檔的 offset 繼續、三種來源的優先順序、`since_date` 的下界與未完成範圍的接續、讀不到或不一致的日檔被拒絕且不呼叫 Slack；以 `swift test --package-path che-slack-mcp --filter ArchiveOffsetTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1] 「Slack archive tool parameters」：不帶 `utc_offset` 的呼叫用日檔記錄的 offset，沒有日檔才用伺服器的，取得歸檔鎖之後再決定一次；以 1.1 的測試與既有的歸檔測試（`--filter Archive`）驗證

## 3. 文件

- [x] 3.1 [after: 2.1] 工具說明、README 與 CHANGELOG 的 Unreleased 說明新的預設；以內容審閱確認
