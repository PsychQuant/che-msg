## 1. 選取

- [x] 1.1 Read a chat name from LINE 26.7 labels：`ChatNameTests` 涵蓋 Example「Rows and the title they match」的新列，修改前失敗；以 `swift test --filter ChatNameTests` 驗證
- [x] 1.2 Switch to one named chat and restore：`ChatSelectionTests` 與 `ChatNameTests` 涵蓋 Example「Another reading of the pressed row」，`DownloadServiceTests` 涵蓋「What the caller is told」；以 `swift test --filter "ChatSelectionTests|DownloadServiceTests"` 驗證
- [x] 1.3 `ChatWindow.row`、`ChatControls.namedCell`、`SelectionWatch` 與 `LineService` 照 requirement 修改；1.1、1.2 通過

## 2. 文件

- [x] 2.1 README 與 `docs/msg-mcp-protocal.md` 說明哪些聊天室可以選、什麼時候要改名；以內容審閱確認
