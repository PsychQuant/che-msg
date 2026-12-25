## 1. 列標題與片段

- [x] 1.1 Read a chat name from LINE 26.7 labels：`ChatNameTests` 涵蓋「N人」不在第二段的列，`LoadedLibraryTests` 涵蓋 Example「A capture without a name」，修正前失敗；以 `swift test --filter "ChatNameTests|LoadedLibraryTests"` 驗證
- [x] 1.2 `ChatWindow.row` 與 `LoadedLibrary.match` 照 requirement 修改；1.1 通過
- [x] 1.3 README 說明哪些列不能指定切換；以內容審閱確認
