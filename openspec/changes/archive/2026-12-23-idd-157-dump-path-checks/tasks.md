## 1. 路徑檢查（測試先寫，先看到失敗）

- [x] 1.1 A dump is not written inside a .claude directory：以 inode 指定的路徑照它指到的項目判斷；以 `MarkdownExporterContractTests` 的 `testAPathByInodeIsJudgedByTheDirectoryItNames` 驗證
- [x] 1.2 Archive tool parameters：以 inode 指定的 `output_dir` 照它指到的目錄判斷；以 `ArchiveToolTests` 的 `testOutputDirByInodeInsideAClaudeDirectoryIsRefused` 驗證
- [x] 1.3 [after: 1.1] A dump is not written inside a .claude directory：CLI 在讀憑證與登入之前檢查路徑；以 `HistoryCommandTests` 的 `testARefusedDumpPathIsReportedBeforeMissingCredentials` 驗證

## 2. 測試與文件

- [x] 2.1 `testARelativeAgentInstructionFileIsRefused` 用自己的暫存目錄；在 `.claude` 底下的目錄執行測試 bundle 驗證
- [x] 2.2 [after: 1.3] README 與 CHANGELOG；以內容審閱驗證
