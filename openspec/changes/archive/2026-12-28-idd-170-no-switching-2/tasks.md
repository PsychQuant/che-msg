## 1. 選對並存對聊天室

- [x] 1.1 先寫測試：`ChatWindowTests`、`LoadedDownloadTests`、`ChatListTests` 涵蓋各個新 Example；修正前失敗
- [x] 1.2 Address an open LINE window by title：名稱只去掉一次人數、每個標頭只讀一次、存檔前再核對、沒有視窗時的回覆；1.1 通過

## 2. 聊天清單搜尋

- [x] 2.1 Read a chat name from LINE 26.7 labels：只有名稱與人數的列也可能是去掉人數的名稱；以 `swift test --filter ChatNameTests` 驗證
- [x] 2.2 Find a chat in the LINE chat list by part of its name：`unique` 與讀不到的列；以 `swift test --filter ChatListTests` 驗證

## 3. 文件

- [x] 3.1 兩份 README 與規格文件寫明 `whole_name`、讀不到的列與名稱的比對順序；以內容審閱確認
