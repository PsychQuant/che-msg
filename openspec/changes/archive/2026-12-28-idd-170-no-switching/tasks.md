## 1. 只讀已經打開的聊天室

- [x] 1.1 先寫測試：`DownloadServiceTests`、`ChatWindowTests` 與 `test_export.py` 涵蓋 Example「Open chats and the answer」「What the caller is told」「No action is possible」「What the tools say about themselves」；修正前失敗
- [x] 1.2 Address an open LINE window by title：`AXOpenChat` 只在開著的視窗中找名稱，移除 Switch to one named chat and restore 的程式與錯誤代碼；1.1 通過，`LoadedDownloadTests` 涵蓋「Nothing is read or saved」「A change during the capture」
- [x] 1.3 Control only the selected chat without the pointer：伺服器執行檔不含 `AXUIElementPerformAction`；以 `test_export.py` 檢查編譯後的執行檔

## 2. 聊天清單搜尋

- [x] 2.1 Read a chat name from LINE 26.7 labels：列與名稱的比對規則不變，只供搜尋使用；以 `swift test --filter ChatNameTests` 驗證
- [x] 2.2 Find a chat in the LINE chat list by part of its name：`unique` 只看其他列；以 `swift test --filter ChatListTests` 驗證 Example「Only other rows make a name not unique」

## 3. 文件

- [x] 3.1 工具說明、三份 README、規格文件、比較表與外掛描述不再承諾切換；以搜尋與內容審閱確認
