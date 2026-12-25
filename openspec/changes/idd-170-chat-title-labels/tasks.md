## 1. 名稱

- [x] 1.1 Read a chat name from LINE 26.7 labels：`ChatNameTests` 涵蓋 Example「Headers and the name they give」「Rows and the title they match」，`ChatControlTests` 涵蓋標頭的位置，修正前失敗；以 `swift test --filter LineCaptureTests` 驗證
- [x] 1.2 `ChatWindow.title`、`ChatControls.namedCell` 與 `LineDownload.run` 照 requirement 讀名稱；1.1 通過

## 2. 切換與還原

- [x] 2.1 Switch to one named chat and restore：`ChatSelectionTests` 涵蓋 Example「Another reading of the pressed row」，`ChatNameTests` 涵蓋按下之後的標頭判斷，修正前失敗；以 `swift test --filter LineCaptureTests` 驗證
- [x] 2.2 `ChatSelection.visit` 與 `AXChatNavigator.select` 照 requirement 還原；2.1 通過

## 3. 先前的片段與文件

- [x] 3.1 `LoadedLibraryTests` 涵蓋 Example「A fragment stored as AD」，修正前失敗；`LoadedLibrary` 照做後通過；以 `swift test --filter LoadedLibraryTests` 驗證
- [x] 3.2 兩份 README 寫明名稱的寫法與限制；以內容審閱與 `python3 tests/che-line-mcp/test_plugin.py` 確認
