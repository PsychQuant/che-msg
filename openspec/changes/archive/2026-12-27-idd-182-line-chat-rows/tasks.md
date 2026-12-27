## 1. 讀換掉的按鈕

- [x] 1.1 `ChatListTests` 涵蓋 Example「LINE has replaced the button of a row」「Rows that LINE has removed」，以及仍讀不到與沒有回答的列；修正前失敗；以 `swift test --filter ChatListTests` 驗證
- [x] 1.2 Find a chat in the LINE chat list by part of its name：`ChatControls` 向列詢問現在的按鈕，略過已移除的列；1.1 通過

## 2. 文件與實測

- [x] 2.1 README 寫明原因與剩下的限制；以內容審閱確認
- [x] 2.2 在 LINE 26.7 的真實清單上唯讀搜尋一次，比較修正前後的 `row_count` 與 `unreadable_row_count`；以工具輸出確認
