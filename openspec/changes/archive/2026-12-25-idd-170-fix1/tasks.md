## 1. 列標題

- [x] 1.1 Read a chat name from LINE 26.7 labels：`ChatNameTests` 涵蓋 Example「Rows and the title they match」的新列，修正前失敗；以 `swift test --filter ChatNameTests` 驗證
- [x] 1.2 `ChatWindow.row` 與 `ChatControls.namedCell` 只接受唯一的讀法；Switch to one named chat and restore 不再打開讀法不明的列；1.1 通過

## 2. 先前的片段

- [x] 2.1 `LoadedLibraryTests` 涵蓋 Example「A verified capture without news」「A named chat comes first」，修正前失敗；以 `swift test --filter LoadedLibraryTests` 驗證
- [x] 2.2 `LoadedLibrary` 照 requirement 補名稱與決定比對順序；2.1 通過

## 3. 文件

- [x] 3.1 README 與 `docs/msg-mcp-protocal.md` 說明列標題的讀法；以內容審閱確認
