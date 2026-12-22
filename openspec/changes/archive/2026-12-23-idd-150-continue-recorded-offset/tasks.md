## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Archive tool parameters」：`ArchiveOffsetTests` 斷言換季後照日檔的 offset 繼續、三種來源的優先順序、`since_date` 的起點、讀不到或不一致的日檔在讀訊息之前被拒絕；以 `swift test --package-path che-telegram-all-mcp --filter ArchiveOffsetTests` 驗證
- [x] 1.2 工具層：`ArchiveToolTests` 斷言不帶 `utc_offset` 的呼叫照日檔記錄的 offset 寫、帶了不同的照舊被拒絕；以 `--filter ArchiveToolTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.2] 「Archive tool parameters」：請求記錄 offset 是不是預設的，`ChatArchiver` 取得歸檔鎖之後改用日檔記錄的 offset 並移動 `since_date` 的起點；以 1.1、1.2 與既有的歸檔測試（`--filter Archive`）驗證

## 3. 文件

- [x] 3.1 [after: 2.1] 工具說明、README 的 Day files 與 CHANGELOG 的 Unreleased 說明新的預設；以內容審閱確認
