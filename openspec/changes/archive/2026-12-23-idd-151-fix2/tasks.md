## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「A dump is not written inside a .claude directory」：`ToolRoutingTests` 斷言 Example「which dump paths are refused」的每一列在 TDLib 模式與本機快取、有沒有匯出根目錄時的結果，被拒絕時不讀訊息、不寫檔；以 `swift test --package-path che-telegram-all-mcp --filter testDumpInsideAClaudeDirectoryIsRefused` 驗證
- [x] 1.2 「A dump is not written inside a .claude directory」：`MarkdownExporterContractTests` 斷言 Example「a relative path」；以 `--filter testARelativePathInsideAClaudeDirectoryIsRefused` 驗證
- [x] 1.3 「Message text is marked as data」：`MessageNoticeTests` 斷言 Example「which tools mark their results」、說明帶同一句、每個工具都列進一張清單，而且把訊息轉成 JSON 的工具沒有列成沒有訊息文字；以 `--filter MessageNoticeTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.2] 「A dump is not written inside a .claude directory」：兩條寫入路徑與 CLI 共用的路徑檢查拒絕 `.claude` 裡的路徑；以 1.1、1.2 與既有的 dump 測試驗證
- [x] 2.2 [after: 1.3] 「Message text is marked as data」：`forward_messages` 的回答與說明帶標示；以 1.3 驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] README、CHANGELOG 與工具參數說明寫出新行為，README 對 `CHE_TELEGRAM_ALL_EXPORT_ROOT` 與代理指示檔風險的說明一致；以內容審閱驗證
