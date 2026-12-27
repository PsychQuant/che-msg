## Context

#100 的 D 項。維護者 2026-10-31 在 `/spectra-discuss` 定案：快取放 `~/.che-msg/telegram/<帳號>/`、別名只在搜尋恰好一個結果時自動記、「上次讀到」是選用參數且結果要說明有被限制。B2、C、A 三項沒有狀態，已隨 0.11.0 出貨；本 change 只做有狀態的快取。

現況（路徑相對 `che-telegram-all-mcp/`）：

- repo 裡沒有任何 `.che-msg` 參照，也沒有任何設定檔或別名儲存。TDLib 資料庫固定在 `TDLibClient.databaseDirectory`（`~/Library/Application Support/che-telegram-all-mcp/tdlib`），帳號沒有被識別。
- 工具有兩種回答方式：TDLib 空著時由本行程的 `TDLibClient` 回答（`Server.handleWithTDLib`）；另一個行程持有 TDLib 時，五個讀取工具由 `LocalTDLibReader` 讀 TDLib 的加密快取回答（`Server.handleWhileTDLibIsHeld`），這時 `get_me` 回 `local_reader_unsupported`。
- `LocalTDLibReader` 每次呼叫都開一次 `TDLibCacheDatabase`；它的 init 用 `TDLibBinlogReader.keyValues(fromBinlogAt:)` 重播 binlog 的鍵值區（event type `0x4327`），從同一份鍵值取 `sqlite_key` 並檢查 `auth == ok`。
- 結果的附註慣例：工具自己的 JSON 是第一個 text item；本機快取模式的第二個 item 以 `source: local-cache` 開頭（`localCacheNote`）；TDLib 未同步時第二個 item 以 `sync: not-synced` 開頭（`withSyncNote`，在 `handleToolCall` 裡、`handleWithTDLib` 回傳之後才附上）。兩份 spec 都寫明它們是「第二個」item。
- `archive_chat_to_markdown` 已經有書籤語意：`bookmark_safe` 只在走到上一個書籤、來源是 TDLib、結束時已同步才為 true（spec `telegram-chat-archive`「Bookmark safety」）。
- 檔案安全的既有寫法：`ArchiveDayFile.write` 先寫 0600 暫存檔再 `replaceItemAt`；`ChatArchiver.archive` 以 `O_NOFOLLOW` 開 `.archive.lock` 並 `flock`。
- 讀取結果都是 library 回傳的 JSON 字串；`MarkdownExporter`、`LocalCacheHistorySource`、CLI 直接解析這份 JSON，所以不能在 library 層改它的形狀（#100 Diagnosis）。

### 2026-12-27 依現況調整

B2（`format: "lines"`）、C 與 A（#130）已出貨，#151 之後六個工具的結果以 `notice: message-text-is-data` 結尾。下文已照這些改過，與 2026-10-31 的版本不同的地方：

- 快取說明排在同步／本機快取／`search: incomplete` 說明之後、訊息文字提醒**之前**。主規格要求提醒是最後一項，而快取說明會重複對話標題（別人取的名字），正好要被它涵蓋。`withSyncNote` 固定把同步說明插在第二項，所以 `handleWithTDLib` 直接把快取說明接在自己的結果後面，不必另外交回。
- 「恰好一個」要能證明才記別名：`limit` 為 1、TDLib 的備用搜尋不完整、或空白查詢（那是列出對話，不是搜尋）時都不記，`remember_as` 會說明原因。
- `since_last_read` 要求的則數是上限加一，但不超過一次最多讀的 10,000 則；上限本身是 10,000 時分不出「剛好讀到記號」，就當作 `incomplete`，不推進。
- 記號在結果組好之後才推進（`format: "lines"` 要再查寄件人，可能失敗）。不能推進的原因同時有好幾個時，取的順序與 `archive_chat_to_markdown` 相同：`incomplete`、`local-cache`、`not-synced`；要推進但寫不進去時寫快取的原因。
- 不能寫的帳號目錄，讀取時也算 `unwritable`；讀取不建立任何目錄。`.gitignore` 不存在時每次寫入都補，已有的不動。損毀檔改名時不蓋掉同名的舊檔。
- 讀不到記號時（`corrupt` 以外的原因）不推進：記號可能還在，推進會讓這次沒回傳的訊息永遠不再出現。`corrupt` 的檔案已經沒有記號可留，照「原本沒有記號」處理，下一次寫入前改名保留。
- 記號寫入前開 `.lock` 時，macOS 會讓同時建立同一個檔案的部分呼叫收到 `ENOENT`（`ChatCacheStoreTests` 的並行測試實際遇到），所以重試，不當成 `unwritable`。
- 說明裡的標題與別名寫成一行（換行寫成 `\n`），免得一個標題看起來像說明的另一行。
- `CheTelegramAllMCPServer` 的內部 init 把 `chatCache` 設為沒有預設值的參數：忘了傳的測試會編譯失敗，而不是寫進真的家目錄。公開的 `init()` 用 `ChatCacheStore()`。
- 與模式無關的邏輯（別名、記號）寫成接受 closure 的函式，所以 TDLib 模式的規則也能不靠真的 TDLib 測試；沒有測試的只剩 `Server.swift` 裡把 `getMe`、`getChat`、同步狀態接上去的幾行。

## Goals / Non-Goals

**Goals:**

- 用 GitHub 帳號名、暱稱、改名前的名字查 `search_chats` 時，只要之前曾經對上過一次，就能直接拿到那個對話，結果標明來自別名、標題有沒有變。
- `get_chat_history` 加 `since_last_read` 後只回傳上次之後的新訊息，結果說明限制了多少、記號有沒有前進。
- 快取在兩種回答方式都能用，各自知道是哪個帳號；不知道帳號時寧可不用。
- 快取壞掉、被鎖、版本較新時，工具照常成功。
- 快取永遠不進 git、只有擁有者讀得到。

**Non-Goals:**

- 不快取訊息內容、對話清單、使用者資料；只存別名與「上次讀到」記號。
- 不新增管理別名的工具（列出、刪除），也不提供關閉快取的開關；要清除就刪 `~/.che-msg/telegram/<user id>/` 裡的檔案（見 Open Questions）。
- 不做別名數量上限或淘汰。
- 不加密檔案內容（依賴檔案權限與磁碟加密）。
- `telegram-all` CLI 不使用快取；telegram-bot 不在範圍內。
- 不改 C 的名稱比對（已出貨）。別名只包在「即時搜尋」的結果外面，不管即時搜尋怎麼比對。
- 不清理寫入中斷留下的 `.tmp` 檔。
- 只保留 `telegram/` 這一層給 Slack，不為 Slack 做任何事。

## Decisions

### 快取位置：`~/.che-msg/telegram/<user id>/`，外加 `.gitignore`

位置是維護者的決定。帳號目錄用十進位 user id 命名，而不是電話或使用者名稱：user id 不會變、不含可讀的個資。根目錄一律從使用者家目錄算（`FileManager.default.homeDirectoryForCurrentUser`），不看目前工作目錄，所以 MCP server 在哪個 repo 底下啟動都寫不進 repo。建立 `~/.che-msg/` 時順手放一個內容為 `*` 的 `.gitignore`，擋住「家目錄本身是 git work tree」這個邊角。TDLib 的 `logout` 只改名 `TDLibClient.databaseDirectory`，碰不到這裡。

替代方案：放在 TDLib 資料庫旁（`~/Library/Application Support/che-telegram-all-mcp/`）。被否決：`logout` 會把整個 `tdlib` 目錄改名，快取若放在裡面就會跟著失效；放在旁邊又跟 Slack 共用不了。

### 本機快取模式從 binlog 的 `my_id` 辨識帳號

這是 Decision comment 留下的問題。結論：**可以**，而且不必多讀任何檔案。

- 本機讀取器已經在重播 binlog 的鍵值區：`TDLibCacheDatabase.init` 呼叫 `TDLibBinlogReader.keyValues(fromBinlogAt:)`，從回傳的字典取 `sqlite_key`、檢查 `auth`。
- TDLib 1.8.60（讀取器驗證過的 commit `cb863c16`，原始碼在 `.build/checkouts/TDLibFramework/td`）把自己的 user id 存在同一個鍵值區：`td/telegram/UserManager.cpp` 的 `UserManager::set_my_id` 執行 `G()->td_db()->get_binlog_pmc()->set("my_id", to_string(my_id.get()))`，非 bot 帳號隨即 `force_sync`；`get_binlog_pmc()` 就是 type `LogEvent::HandlerType::BinlogPmcMagic = 0x4327`（`td/telegram/logevent/LogEvent.h`）的鍵值區，與讀取器的 `binlogPMCEventType` 相同。
- `UserManager::load_my_id` 讀這個鍵：值是十進位整數就用；不是的話試舊格式 `substr(5)`，成功就改寫成十進位。`AuthManager` 在 `auth == ok` 的啟動路徑呼叫 `load_my_id`，拿不到有效值時記 `Restore unknown my_id` 並送 `getMe`。所以已登入的 binlog 正常都有十進位的 `my_id`，例外是剛登入、還沒收到自己的使用者資料的短暫期間。

做法：`TDLibCacheDatabase` 從同一份鍵值解析 `my_id`（只接受正的十進位整數，不實作舊格式；TDLib 每次啟動都會把舊格式改寫掉），經 `LocalTDLibReader.Result.accountUserId` 交給 server。解析不到就是 `account_unknown`：該次呼叫完全不碰快取。**不**猜帳號（例如「只有一個帳號目錄就用它」）：猜錯會把一個帳號的別名用在另一個帳號上。

測試：讀取器的 fixture 從未登入過，沒有 `my_id`；測試用既有的 `LocalReaderFixture.appendBinlogEvents([.keyValue("my_id", "1234567")])` 補上，與 `auth` 的做法相同。

### TDLib 模式用 `getMe`，每個 client 只問一次

依 Decision comment，TDLib 模式的帳號來自 `getMe`。`TDLibClient` 持有一個只記成功值的 memo（`AccountIdMemo`，包住一個 async 取值 closure），第一次需要時呼叫 TDLib `getMe` 取 `id`，之後同一個 client 直接用；`logout` 與閒置關閉都會丟掉 client，memo 跟著消失。memo 是獨立型別，所以「只問一次、失敗不記」可以不靠 TDLib 做單元測試。

替代方案：TDLib 模式也讀 binlog 的 `my_id`。兩者其實是同一個值（`getMe` 回的就是 TDLib 的 `my_id` 使用者），但 TDLib 模式要讀 binlog 就得在每次呼叫重播整個鍵值區（大小未量測）；`getMe` 則由 TDLib 先從記憶體或本機資料庫回答（`UserManager::get_me` 先查 `have_user_force`，沒有才向伺服器查），而且每個 client 只問一次。

### `ChatCacheStore` 是快取的唯一擁有者

新模組 `Sources/TelegramAllLib/ChatCache/`。`ChatCacheStore` 擁有 `~/.che-msg/telegram/` 底下的一切；server 只透過它的四個操作讀寫，不知道路徑、檔案格式、權限、鎖、損毀處理與版本。

- `ChatCacheStore(root:now:lockTimeout:)`：`root` 預設 `~/.che-msg`，測試傳暫存目錄；`now` 給時間戳；`lockTimeout` 預設 2 秒。
- `store.account(userId) -> AccountCache`，不做 I/O。
- `AccountCache` 的操作：
  - `alias(forKey:) -> CacheRead<AliasRecord?>`
  - `recordAliases(_ texts: [String], chatId:, title:) -> CacheUnavailable?`（一次鎖內寫入查詢與 `remember_as` 兩筆）
  - `lastReadMark(chatId:) -> CacheRead<Int64?>`
  - `advanceLastReadMark(chatId:, to:) -> CacheUnavailable?`（寫入 `max(舊值, 新值)`）
- 不變式：目錄 0700、檔案 0600，從建立那一刻起；路徑上任何一段是 symlink 或屬於別的使用者就拒用；寫入一律「同目錄暫存檔 → rename」；讀改寫全程持有 `.lock`；記號不會變小；版本大於 1 的檔案永不修改。
- 錯誤：封閉的六個原因 `CacheUnavailable`（`account_unknown`、`unsafe_path`、`unwritable`、`corrupt`、`unsupported_version`、`busy`），以回傳值表達、不 throw，呼叫端不可能因為快取而讓工具失敗。讀取遇到損毀或新版本檔案時，`CacheRead` 帶空值與原因。
- 呼叫端不再需要知道的事：快取在哪、帳號目錄怎麼選、檔案格式與版本、權限怎麼收緊、多個 MCP 行程怎麼排隊、損毀檔怎麼保留、別名鍵怎麼正規化（`AliasKey.of(_:)` 是 store 的一部分）。

替代方案：在 `Server.swift` 直接讀寫 JSON 檔。被否決：TDLib 模式與本機快取模式兩條路徑都要用，權限、鎖、損毀處理會重複兩次，而且無法在不啟動 server 的情況下測試。

### 原子取代加跨行程 advisory lock

每次變更都寫完整新內容到同目錄的 `.<檔名>.<UUID>.tmp`（建立時就是 0600），再 rename 蓋過原檔；讀者只會看到舊的或新的完整內容。單靠原子取代擋不住「兩個行程同時讀改寫，後寫的蓋掉先寫的」，所以讀改寫全程持有帳號目錄裡 `.lock`（`O_NOFOLLOW`，0600）的 `flock(LOCK_EX)`。flock 綁在開檔描述上，同一行程裡兩個並行的工具呼叫各自開檔，也會互相排隊。

等鎖用 `LOCK_NB` 輪詢，最多 2 秒，等不到就放棄這次變更（`busy`）。2 秒是設計上限，不是量測值：持鎖者只做一次小檔案的讀改寫，預估遠小於 100 ms；`ChatCacheStoreTests` 的並行測試會量實際持鎖時間，若超過 100 ms 要回頭檢查這個上限。

替代方案：阻塞式 `flock` 不設上限。被否決：快取是盡力而為的功能，不該讓工具呼叫無限期等待。

### 快取失敗只停用，不讓工具失敗

快取的價值是省一次查詢或少讀幾則訊息；它壞掉時，最壞的結果應該是「跟沒有快取一樣」。所以任何原因都只讓快取在該次呼叫或該次變更停用，工具照常回答，只有呼叫端要求了快取功能（`remember_as`、`since_last_read`）或別名回答了搜尋時，才在結果裡說明。

損毀檔讀成空值；下一次寫入前先改名成 `<檔名>.corrupt-<UTC yyyyMMdd-HHmmss>` 保留，不刪（與 `logout` 改名不刪的慣例一致）。`version` 大於 1 的檔案讀成空值且永不修改，避免舊 binary 把新 binary 的資料蓋掉。

### 別名只在即時搜尋恰好一個結果時記錄，`remember_as` 補上帳號名與暱稱

「只在恰好一個結果時自動記」是維護者的決定；零個或多個（含同名的人）都不記，也不改既有的別名。只靠自動記錄，GitHub 帳號名或暱稱永遠記不起來：那個查詢本身就是查不到才需要別名。所以 `search_chats` 加選用參數 `remember_as`：呼叫端查到（例如用名字）恰好一個對話時，順便把先前查不到的名字記成別名。它仍受「恰好一個結果」約束，不是手動維護的別名表。這個參數是本 change 補的，不在 Decision comment 裡（見 Open Questions）。

別名鍵：去掉所有空白字元，再做不分大小寫與全半形的 folding（`folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)`）。不忽略詞序：姓名順序由 C 的即時比對處理，別名只補即時比對找不到的東西。同一個鍵已經指向同一個 chat id 與標題時不寫入，避免每次搜尋都重寫檔案。`remember_as` 最長 128 字元是設計上限，不是量測值：GitHub 帳號名最長 39 字元，Telegram 的名與姓各最長 64 字元；128 容得下帳號名、暱稱與單一姓名欄位，名與姓都用滿上限的全名會被拒絕，但這只影響 `remember_as`，不影響即時搜尋。

替代方案：同一個 session 裡「先查不到、後查到」就把先前的查詢記成別名。被否決：無法分辨兩次查詢是不是在找同一個人，會把無關的名字連起來。

### 別名只在即時搜尋回空時使用

別名永遠排在即時搜尋之後：即時搜尋有任何結果就原樣回傳，不查別名。這樣過時的別名（例如後來出現了同名的第二個人）不會蓋掉即時結果。即時搜尋回空時才查別名，用 chat id 讀出對話（TDLib 用 `getChat`；本機快取模式用讀取器新增的 `getChat(chatId:)`，讀 `TDLibCacheDatabase.chat(id:)`），回傳一個元素的對話陣列，標題是**目前**的標題，快取說明列出記錄時的標題與是否改變。讀不到對話（TDLib 回錯誤，或本機快取裡該對話是 `unknown`）就回空陣列並說明，別名不刪：本機快取讀不到不代表對話不存在。別名回答的結果不觸發任何記錄，避免別名自我強化。

### `since_last_read` 在 MCP 層過濾，不改 library 的讀取

server 照預設路徑讀（`max_messages` 預設為 `limit`，走 bulk pagination），只是多要一則（上限加一），再把 JSON 陣列裡 `id` 大於記號的留下、截到上限，重新編碼。多要一則是為了分辨「剛好有上限那麼多則新訊息」與「新訊息比上限多」：前者第上限加一則就是記號或更舊的訊息。過濾與「記號要不要前進」是純函式 `LastReadWindow`，不碰 I/O。

`since_last_read` 與 `from_message_id`（非 0）、`since_date`、`until_date` 互斥，在 `parseGetChatHistoryArgs` 回參數錯誤；這三者定義的是另一種範圍，合起來的語意不清楚。

重新編碼用 `.sortedKeys`，也就是 #101 拿掉 `.prettyPrinted` 之後 library 的寫法；#101 合併前，過濾後的輸出只差在排版空白，欄位相同。測試比對解析後的 JSON，不比對位元組。

替代方案：在 `TDLibClient.getChatHistory` 與 `LocalTDLibReader.getChatHistory` 加 `afterMessageId` 參數，讀到記號就停。被否決：要改 `LocalCacheReading` 的 `getChatHistory` 簽章（三個測試替身與 `LocalCacheHistorySource` 跟著改），又跟 #73 改同一個函式；而 MCP 層過濾讀的訊息數與不帶參數時相同，只多一則。

### 記號前進規則沿用 `bookmark_safe`

記號只在三件事同時成立時前進到結果中最大的 id：讀到了上一個記號（或對話開頭，或原本沒有記號）、TDLib 回答、結束時已同步。否則不動，原因是 `incomplete`、`local-cache`、`not-synced` 之一，用詞與 `archive_chat_to_markdown` 的 `bookmark_unsafe_reason` 相同。

理由：記號的意思是「這個 id 以前的訊息都已經交給過呼叫端」。新訊息比上限多時，只回傳最新的幾則，若把記號推到最新，中間沒讀到的那些就永遠不會再被 `since_last_read` 送出。本機快取只有 TDLib 載入過的訊息，中間可能有缺；TDLib 未同步時同理。這兩種情況下仍然**套用**記號過濾（結果仍然只有新訊息），只是不推進。

替代方案：一律推進到最新、在說明裡列出缺口。被否決：呼叫端沒照說明補讀時，缺口裡的訊息就安靜地消失。

### 快取說明是自成一項的 content item，排在訊息文字提醒之前

沿用既有附註的格式：第一行機器可讀（`cache: ` 加上適用的事實：`alias`、`remembered` 或 `not-remembered`、`last-read`，依此順序以 `, ` 分隔），後面是給人讀的細節。`source: local-cache` 與 `sync: not-synced` 仍是第二個 item，`notice: message-text-is-data` 仍是最後一個，既有的 spec 不必修改。

只在三種情況出現：別名回答了搜尋、帶了 `remember_as`、帶了 `since_last_read: true`。自動記錄查詢本身不出說明，預設呼叫的輸出因此完全不變。

### 與 `format: "lines"` 的關係

`since_last_read` 的過濾在 `format` 的轉換之前：先決定留哪些訊息，再決定怎麼呈現，所以兩種格式留下的訊息相同。`search_chats` 上，別名的邏輯包在即時搜尋（含 #100 的名稱比對與它的備用搜尋）之外，不改它的比對。

## Implementation Contract

**行為**

- `search_chats(query, limit?, remember_as?)`：
  - 即時搜尋恰好一個對話 → 回傳不變；鍵非空時把 `query` 記成別名（不出說明）；有 `remember_as` 也一起記，結果附快取說明 `cache: remembered`。
  - 即時搜尋零個或多個 → 不記；有 `remember_as` 時附 `cache: not-remembered`，說明找到幾個。
  - 即時搜尋零個且有別名 → 回傳該對話（目前標題），附 `cache: alias`；讀不到該對話 → `[]` 加說明。
- `get_chat_history(..., since_last_read: true)`：只回比記號新的訊息（上限照 `max_messages` 或 `limit`），附 `cache: last-read`；記號依「記號前進規則」更新。
- 不帶這兩個參數的呼叫：輸出與現在相同；`get_chat_history` 不讀寫快取；`search_chats` 只在恰好一個結果時寫入別名。

**介面與資料形狀**

- `search_chats` 新增屬性 `remember_as`（string）；`get_chat_history` 新增屬性 `since_last_read`（boolean）。工具數不變。
- `LocalTDLibReader.Result` 新增 `accountUserId: Int64?`（init 參數預設 `nil`）；`LocalCacheReading` 新增 `getChat(chatId:) throws -> LocalTDLibReader.Result`。
- `TDLibCacheDatabase` 新增 `accountUserId: Int64?`（解析 binlog 的 `my_id`）。
- `TDLibClient` 新增 `accountUserId() async -> Int64?`（經 `AccountIdMemo`）。
- `CheTelegramAllMCPServer` 的內部 init 新增 `chatCache: ChatCacheStore` 參數，沒有預設值；公開的 `init()` 傳 `ChatCacheStore()`。
- 檔案（例子全為虛構）：

  `~/.che-msg/telegram/1234567/aliases.json`
  ```json
  {"aliases":{"mira-codes":{"chat_id":777,"recorded_at":"2026-10-20T03:00:00Z","text":"mira-codes","title":"Mira Lune"}},"version":1}
  ```
  `~/.che-msg/telegram/1234567/last-read.json`
  ```json
  {"chats":{"777":{"message_id":105,"updated_at":"2026-10-20T03:05:00Z"}},"version":1}
  ```
  時間一律 UTC、帶 `Z`。另有 `.lock`（空檔）。

- 快取說明（例）：
  ```
  cache: alias
  alias "mira-codes" -> chat 777, recorded 2026-10-20T03:00:00Z
  recorded title: Mira Lune
  title changed: yes
  ```
  ```
  cache: last-read
  chat 777: last-read mark before this call: 101
  returned 3 messages newer than the mark
  mark still 101 (incomplete): more messages are newer than the mark than the 3 asked for, and only the newest were returned; call again with a larger max_messages to get them all
  ```

**失敗模式**

- 六個原因以外不新增；原因只出現在快取說明裡，工具結果的 `isError` 不受影響。
- `remember_as` 的鍵為空或超過 128 字元、`since_last_read` 與 `from_message_id`／`since_date`／`until_date` 同時出現：參數錯誤，與現有參數檢查同樣以 `isError: true` 回傳，不搜尋、不讀取。

**驗收**

- `swift test --skip E2ETests`（`che-telegram-all-mcp`）全過，其中：
  - `ChatCacheStoreTests`：權限與 `.gitignore`、symlink 與他人擁有的路徑、損毀檔改名保留、新版本檔不動、兩個行程同時寫入兩筆都保留、等鎖逾時回 `busy`、記號不變小、根目錄不取自工作目錄。
  - `LastReadWindowTests`：spec 的「mark transitions」表逐列。
  - `AccountIdMemoTests`：成功只取一次、失敗不記。
  - `LocalReaderBinlogTests`：spec 的 `my_id` 表逐列。
  - `ChatCacheToolTests`（以暫存根目錄與假讀取器建立 server，走本機快取模式路徑）：別名記錄、同名不記、`remember_as`、別名回答與標題改變、即時結果優先、`since_last_read` 的過濾與 `local-cache` 不前進、參數互斥、快取說明的位置與第一行、`account_unknown`。
  - `ServerDumpChatToolTests.testGetChatHistoryProperties` 改成九個屬性。
- TDLib 模式的接線（`getMe`、`getChat`、同步狀態）沒有不靠真 TDLib 的測試；以 `LastReadWindow`、`AccountIdMemo` 的單元測試加上程式碼審查涵蓋，E2E 不新增。

**範圍**

- 在範圍內：上列行為、`ChatCache` 模組、server 接線、讀取器的帳號與單一對話讀取、測試、README／skill／兩份 CHANGELOG 的文件。
- 不在範圍內：Non-Goals 所列；版號與 plugin pin；已出貨的 A、B、C。

## Risks / Trade-offs

- [別名指向錯的人（記錄當時只認得一個同名者）] → 別名只在即時搜尋回空時使用；結果標明來自別名、列出記錄時的標題與是否改變。
- [記號把沒讀到的訊息當成已讀] → 記號只在讀到上一個記號、TDLib 回答、已同步時前進；其他情況照樣過濾但不推進。
- [新訊息比上限多時，記號一直不前進，每次都回同樣最新的幾則] → 說明裡寫出原因與做法（加大 `max_messages`）；這是刻意選擇不漏訊息的代價。
- [聯絡人標題與 chat id 以明文存在磁碟上] → 只有擁有者讀得到（0700／0600）、不在任何 repo、`.gitignore` 擋住家目錄是 repo 的情況；加密不在範圍內。Time Machine 等本機備份會包含它，與 TDLib 資料庫相同。
- [別名檔無上限成長] → 估計每筆約 150 位元組，一千筆約 150 KB（估計值，未量測）；每次搜尋只在回空或恰好一個時讀寫一次。要確認的量測：實際使用一個月後 `aliases.json` 的大小。這個估計若錯，需要另開 change 加淘汰規則。
- [等鎖最多 2 秒，期間佔住一條執行緒] → 只有兩個行程同時寫同一個帳號的快取才會等；上限保證不會無限期。
- [其他未合併的分支也改 `Server.swift`、`TDLibClient.swift`、`HandlerArgs.swift`] → 新邏輯放在新檔案，這三個檔只留接線。
- [同一個帳號的記號由所有 session 共用：一個 session 讀走的新訊息，另一個 session 用 `since_last_read` 就看不到] → 說明與 README 寫明；不帶參數的讀取永遠拿得到全部。

## Migration Plan

- 不需要遷移：目錄在第一次寫入時才建立；沒有快取時一切照舊。
- 回復：刪除 `~/.che-msg/telegram/<user id>/` 即可回到沒有快取的狀態；舊版 binary 不讀這個目錄。
- 發布：隨下一個 binary 版本，版號與 plugin pin 走既有發版流程。

## Open Questions

- `remember_as` 是本 change 補的參數，用來在「只在恰好一個結果時記」的規則下記住帳號名與暱稱；維護者已同意照這個設計做；名稱與語意隨 binary 發布後才算定案。
- 是否要有關閉快取的開關或刪除別名的工具：本 change 都不做，自動記錄因此是無聲且無法從工具關閉的。
