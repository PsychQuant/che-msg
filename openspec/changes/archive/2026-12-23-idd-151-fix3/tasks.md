## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「A dump is not written to an agent instruction file」：`ToolRoutingTests` 斷言 Example「which file names are refused」的每一列在 TDLib 模式與本機快取、有沒有匯出根目錄時的結果；以 `swift test --package-path che-telegram-all-mcp --filter testDumpToAnAgentInstructionFileIsRefused` 驗證
- [x] 1.2 「A dump is not written to an agent instruction file」：`MarkdownExporterContractTests` 斷言 Example「bare and relative names」；以 `--filter testARelativeAgentInstructionFileIsRefused` 驗證
- [x] 1.3 「Media download into the archive」：`ArchiveMediaTests` 斷言 Example「saved names」「a new download」「an earlier archive」；以 `--filter ArchiveMediaTests` 驗證。最後一個在修改前就通過（固定既有行為），另以暫時改成依檔名判斷確認它會失敗

## 2. 實作

- [x] 2.1 [after: 1.1, 1.2] 「A dump is not written to an agent instruction file」：dump 共用的路徑檢查拒絕封閉清單裡的檔名；以 1.1、1.2 驗證
- [x] 2.2 [after: 1.3] 「Media download into the archive」：媒體檔名是清單裡的名稱時加底線；以 1.3 驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2] README、CHANGELOG 與工具參數說明寫出新行為與舊歸檔的處理；以內容審閱驗證
