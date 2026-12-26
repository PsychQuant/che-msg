## 1. 讀清單

- [x] 1.1 `ChatListTests` 涵蓋 Example「Queries and the names they find」「Rows that cannot be read are counted」「Rows as LINE 26.7 builds them」「Two chats with one name」「A message never passes for a name」「More matches than the limit」，修正前失敗；以 `swift test --filter ChatListTests` 驗證
- [x] 1.2 Find a chat in the LINE chat list by part of its name：`ChatList` 讀唯一的聊天清單，只讀標題，10 秒內讀不完就停；1.1 通過

## 2. 工具

- [x] 2.1 `ChatListServiceTests`、`test_export.py`、`test_plugin.py` 涵蓋 Example「A caller that has only part of the name」、Keep exports independent from native access 與 Register the local che-msg plugin，修正前失敗
- [x] 2.2 `search_chat_list` 只在預設的私有匯出模式註冊，標為唯讀；2.1 通過

## 3. 文件與實測

- [x] 3.1 三份 README 與 `docs/msg-mcp-protocal.md` 寫明工具、限制與工具數目；以內容審閱確認
- [x] 3.2 在 LINE 26.7 上用部分名稱搜尋一次，不按任何東西，確認找到唯一的聊天室；以工具輸出確認
