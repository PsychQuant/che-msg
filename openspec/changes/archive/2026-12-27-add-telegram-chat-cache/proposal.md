## Why

telegram-all 每次找對話、讀紀錄都從零開始：用 GitHub 帳號名或暱稱查 `search_chats` 永遠回空，只能換字再查；想知道「上次之後有什麼新訊息」只能把整頁紀錄再讀一次（PsychQuant/che-msg#100 的 D 項）。維護者 2026-10-31 決定把這兩樣記在一份全域、以帳號分目錄的本機快取裡，讓「每次呼叫的回傳更短」。不需要狀態的部分已經隨 0.11.0 出貨：姓名順序與空格、精簡輸出（`format: "lines"`）與送出確認（#130）。

這份 change 寫於 2026-10-31；2026-12-27 實作前依當時的程式碼與主規格調整過，差異列在 design 的「2026-12-27 依現況調整」。

## What Changes

- 新增全域本機快取 `~/.che-msg/telegram/<account>/`：每個 Telegram 帳號一個目錄（以該帳號的 user id 命名），目錄 0700、檔案 0600，寫入一律先寫暫存檔再改名取代，跨行程的讀改寫以 advisory lock 排隊。快取在每個 repository 之外，TDLib 的 `logout`（本機重設）不會動到它；`telegram/` 這一層保留給日後的 Slack。
- 快取以帳號分目錄，帳號的辨識在兩種模式都有來源：TDLib 模式用 `getMe` 的 user id（每個 TDLib client 只問一次）；另一個行程持有 TDLib、由本機快取模式回答時，讀 binlog 鍵值區的 `my_id`（TDLib 1.8.60 `UserManager::set_my_id` 以十進位字串寫入，與本機讀取器已在讀的 `auth`、`sqlite_key` 同一個鍵值區）。讀不到帳號時，該次呼叫不讀也不寫快取，有要求快取功能的呼叫會在結果裡說明原因。
- **別名**：查詢字串 → chat id。
  - `search_chats` 的即時搜尋恰好回一個對話時，自動記下這個查詢；回零個或多個（含同名的人）一律不記。`limit` 是 1、搜尋被標為不完整、或查詢是空白時，「恰好一個」不能證明，也不記。
  - `search_chats` 新增選用參數 `remember_as`：即時搜尋恰好回一個對話時，額外把這個名字（例如 GitHub 帳號名、暱稱）記成該對話的別名；不是恰好一個時不記，並在結果裡說明。
  - 只有即時搜尋回零個時才查別名。別名提供的結果仍是同形狀的對話陣列、帶對話**目前**的標題，另附一則說明：來自哪個別名、記錄時的標題、標題是否已經改變。
- **上次讀到**：`get_chat_history` 新增選用參數 `since_last_read`（布林）。為 true 時只回傳比該對話「上次讀到」記號更新的訊息，並在結果裡說明這次被限制了多少。記號只在讀到了上一個記號（或對話開頭、或還沒有記號）、來源是 TDLib、且 TDLib 已與 Telegram 同步時才前進，規則與 `archive_chat_to_markdown` 的 `bookmark_safe` 相同。不帶這個參數的讀取行為完全不變，也不讀寫快取。
- 快取壞掉不會讓工具失敗：目錄無法寫入、檔案損毀（移到旁邊保留、不刪）、版本比這個 binary 新（不覆寫）、鎖等不到，都只讓快取在該次呼叫停用，並在有要求快取功能的結果裡說明。
- 文件：`che-telegram-all-mcp/README.md` 的工具表與一段快取說明、`plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md` 兩個工具的參數列、兩份 CHANGELOG 的 `[Unreleased]`。

## Non-Goals (optional)

見 design.md 的 Goals / Non-Goals。

## Capabilities

### New Capabilities

- `telegram-chat-cache`: 全域本機快取的位置、權限、原子寫入與跨行程排隊、帳號辨識、別名的記錄與使用、「上次讀到」記號的套用與前進、快取失效時的行為，以及結果裡的快取說明。

### Modified Capabilities

- `telegram-history-export`: `get_chat_history` 的參數從八個變成九個（新增選用的 `since_last_read`）。

## Impact

- Affected specs: `telegram-chat-cache`（新增）、`telegram-history-export`（修改「`get_chat_history` MCP tool supports filtering and auto-pagination」）
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/ChatCacheStore.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/AliasKey.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/LastReadWindow.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatCache/AccountIdMemo.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ChatCacheResponses.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ChatCacheStoreTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LastReadWindowTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/AccountIdMemoTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ChatCacheToolTests.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ArchiveToolTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalCacheArchiveTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderBinlogTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md, plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md, plugins/che-telegram-mcp/CHANGELOG.md
  - Removed: none
- 使用者的檔案系統：第一次用到快取時建立 `~/.che-msg/`（含一個內容為 `*` 的 `.gitignore`）、`~/.che-msg/telegram/`、`~/.che-msg/telegram/<user id>/`。裡面有聯絡人的對話標題與 chat id，只在本機。
- 與其他工作的交集：另有未合併的本機分支改 `create_group`、id 清單參數與 `send_document` 的限流處理，會碰到同樣的 `Server.swift`、`TDLibClient.swift`、`HandlerArgs.swift`；本 change 在這三個檔的改動集中在兩個 case 與少數新增的宣告。
- 發布：行為要隨新 binary 才到使用者手上；版號與 plugin pin 走既有的發版流程，不在這個 change 裡改。
