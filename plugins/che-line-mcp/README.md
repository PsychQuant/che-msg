# che-line-mcp

這個 Claude Code 外掛以 stdio 啟動本機的 `CheLineMCP --exports`。啟動時不要求權限、不下載程式、不操作 LINE。

## 從本機壓縮檔使用

解壓縮後，從包含 `che-line-mcp` 資料夾的位置執行下列指令。壓縮檔適用於檔名標示的處理器架構，不包含任何聊天室資料。

```sh
./che-line-mcp/server/CheLineMCP --setup
./che-line-mcp/server/CheLineMCP --check-accessibility
claude --plugin-dir ./che-line-mcp
```

## 從 che-msg 專案使用

在專案根目錄執行建置和一次性的權限設定。macOS 27.3 起只要求控制 LINE。請在相同的執行環境核對權限。

```sh
(cd che-line-mcp && swift build -c release --disable-automatic-resolution)
che-line-mcp/.build/release/CheLineMCP --setup
che-line-mcp/.build/release/CheLineMCP --check-accessibility
claude --plugin-dir ./plugins/che-line-mcp
```

啟動程式依序尋找主機以 `CHE_LINE_MCP_BINARY` 設定的絕對路徑、外掛內的 `server/CheLineMCP`、同一份 che-msg 專案的正式版執行檔、`~/.local/bin/CheLineMCP`。需使用相同版本的執行檔。開發版尚未上傳遠端市集。

## 七項工具

- `download_chat_history` 只擷取已載入的片段。聊天室要先在 LINE 裡打開。傳入 `{"chat_title":"讀書會"}` 指定完整名稱（群組不必寫人數），也可傳入 `{}` 使用唯一開啟的聊天室。沒有打開時不擷取：請打開它，回到原本的 App，再試一次。**程式不會自行切換聊天室**，因為那會讓 LINE 跳到前景，也可能顯示已讀。
- `search_chat_list` 用名稱的一部分搜尋 LINE 的聊天清單，例如 `{"query":"小晴"}`，回傳聊天室的名稱。要下載時，先在 LINE 裡打開那個聊天室，再把名稱交給 `chat_title`。`whole_name` 為 `false` 表示名稱可能被截短了，請只打開那個聊天室，再不指定名稱下載。只讀清單，不切換，不觸發已讀。LINE 有些列不提供名稱，`unreadable_row_count` 不是 0 時，找不到不代表沒有這個聊天室。
- `get_chats`、`get_chat`、`search_chats`、`get_chat_history`、`search_messages` 只讀取本機已保存的資料。查詢內容會傳給呼叫工具的用戶端。

下載時 LINE 須保持在背景，且視窗未隱藏或縮小。`search_chat_list` 不要求 LINE 在背景。工具不會使用滑鼠、送按鍵或打開儲存視窗。無法唯一核對對話或內容不足時會明確回報限制，不保證完整歷史。原生資料庫直讀與較早的 `che-archive-lines` 外掛均不會作為備援。

若是從原始碼建置，請參閱專案的 `che-line-mcp/README.md`。自訂來源可直接用 `CheLineMCP --exports /絕對路徑/chat.txt` 啟動唯讀模式。
