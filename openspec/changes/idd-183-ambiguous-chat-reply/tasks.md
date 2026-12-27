## 1. 測試（先寫，看到失敗）

- [x] 1.1 Switch to one named chat and restore：`ChatNameTests` 涵蓋 Example「Which name is refused」，以 `swift test --package-path che-line-mcp --filter ChatNameTests` 驗證
- [x] 1.2 Switch to one named chat and restore：`DownloadServiceTests` 對 Example「Which chat to rename」的三種情況各有一個測試，以 `--filter DownloadServiceTests` 驗證
- [x] 1.3 Read a chat name from LINE 26.7 labels：`ChatNameTests` 涵蓋 Example「The open chat's row looks like a group」，固定既有行為，修改前後都通過

## 2. 實作

- [x] 2.1 [after: 1.1] `ChatControls.pairedCells` 分開三種原因碼，`AXChatNavigator.validatePair` 改用它；以 1.1 驗證
- [x] 2.2 [after: 1.2] `LineService` 對三種原因碼各給一則回覆，`reason` 都是 `chat_ambiguous`；以 1.2 驗證

## 3. 文件

- [x] 3.1 README 與 `docs/msg-mcp-protocal.md` 寫明會回到同名的另一個聊天室，以及回覆會說要改哪一個；以內容審閱確認
