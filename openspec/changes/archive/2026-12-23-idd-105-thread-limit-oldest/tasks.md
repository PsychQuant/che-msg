## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Conversation read tools」：`ThreadPagingTests` 斷言 `limit: 1` 能走完三則回覆的串（串頭算不算在 Slack 的 `limit` 裡、續讀時附不附串頭都一樣）、兩個參數都送到 Slack、串頭只在不帶 `oldest` 時回傳、為了 `limit` 截掉時 `has_more` 為 true、頁面太短時照 cursor 再讀；以 `swift test --package-path che-slack-mcp --filter ThreadPagingTests` 驗證
- [x] 1.2 「Conversation read tools」：`ReadArgumentTests` 斷言超出範圍的 `limit` 與格式不對的 `oldest` 在呼叫 Slack 之前被拒絕，`ToolListTests` 斷言 schema 的範圍與預設；以 `--filter "ReadArgumentTests|ToolListTests"` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.2] 「Conversation read tools」：`get_thread_replies` 接受 `limit` 與 `oldest`；以 1.1、1.2 的測試與既有的 `ThreadRepliesToolTests` 驗證

## 3. 文件

- [x] 3.1 [after: 2.1] 工具說明、README 的工具表與 CHANGELOG 的 Unreleased 說明新參數與新的預設；以內容審閱確認
