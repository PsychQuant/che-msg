## 1. 解析

- [x] 1.1 Clipboard import：`ClipboardListTests` 檢查第一次讀取的五種失敗各有自己的訊息、不引用內容（標記 `spectra-scenario: slack-credentials / Each kind of unusable first read has its own message / what the first read holds decides the message`），先看到失敗再改 `ClipboardImport`；以 `swift test --package-path che-slack-mcp --filter ClipboardListTests` 驗證
- [x] 1.2 Clipboard import：不完整的項目跳過、印筆數與缺的欄位、完整的照常匯入（標記 `spectra-scenario: slack-credentials / An incomplete workspace is skipped / two of three workspaces are incomplete`）；項目的解碼搬到 `WorkspaceEntry`，與 `SlackLocalConfig` 共用；以同一個指令與 `--filter LocalConfigTests` 驗證

## 2. 說明文字

- [x] 2.1 Clipboard import：第一步寫明貼在瀏覽器的 JavaScript console、不是這個終端機，並指出 `--from-desktop`（標記 `spectra-scenario: slack-credentials / The first step says where the line goes / the first step names the console and the desktop import`）；以 `--filter ClipboardListTests` 驗證
- [x] 2.2 既有的兩個 Scenario 的測試加上標記；以 `--filter AuthImportTests` 驗證

## 3. 剪貼簿實作

- [x] 3.1 `PasteboardClipboard` 搬進 `SlackAllCore`、可指定 pasteboard，`PasteboardClipboardTests` 用私有的 pasteboard 測 `text()` 與 `clear()`；以 `--filter PasteboardClipboardTests` 驗證

## 4. 文件

- [x] 4.1 `che-slack-mcp/README.md` 與 `che-slack-mcp/CHANGELOG.md` 的 `## [Unreleased]` 說明新的行為；以內容審閱確認
