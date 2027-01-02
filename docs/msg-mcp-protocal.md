# 訊息 MCP 共用規格與 LINE 功能對照

[下載四個訊息 MCP 的函式與功能限制比較表（CSV）](msg-mcp-comparison.csv) · [工具命名建議](#跨平台工具命名) · [Telegram 的 30 項基準](#telegram-的-30-個工具逐項對照)

## 跨平台工具命名

**相同用途、相同範圍的操作，建議沿用同一個工具名稱。** Telegram 個人版與 LINE 查詢模式已共用 `get_chats`、`get_chat`、`search_chats`、`get_chat_history`、`search_messages`。各伺服器只註冊自己能執行的操作。

[MCP 工具命名規格](https://modelcontextprotocol.io/specification/2026-07-28/server/tools#tool-names)把名稱的唯一性限定在單一伺服器。用戶端整合多個伺服器時，可用自己配置的連線識別碼和工具名共同定位，例如 `(telegram-all, get_chats)` 和 `(che-line-exports, get_chats)`。這是選擇連線的示例，兩條連線送出的 `tools/call` 都使用 `name = get_chats`。同一伺服器的多個帳號也可能共用 `serverInfo.name`，不能單靠它辨識連線。

### 比較表怎麼讀

[CSV](msg-mcp-comparison.csv) 以功能分成 58 列。四個服務欄列出實際的 `tool.name`，「—」表示該版本沒有提供對應的 MCP 工具。建議名稱和別名尚未變更程式。必填參數依公開的 `inputSchema` 列出，執行時仍受帳號、權限和資料來源限制。

| 服務 | 核對的工具數 | 主要限制 |
|---|---:|---|
| [Telegram 個人版](../che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift) | 舊工作分支 30，主分支基準 32 | 使用個人身分。主分支基準另有 `send_photo`、`send_document`，並為 `get_contacts` 增加 `limit`。 |
| [Telegram Bot](../che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift) | 31 | 以 Bot 身分收發和管理。`get_updates` 只取得 Bot 的更新事件，無法任意回查歷史。 |
| [Slack](https://github.com/PsychQuant/che-msg/blob/9c94c40ba02bca278ff623c55671d53117c4cea8/che-slack-mcp/Sources/CheSlackMCPCore/SlackToolHandler.swift) | 主分支基準 9 | 較早的 3568a07 工作分支沒有 Slack 套件。多工作區時一般操作要指定 `workspace`。歷史訊息和討論串回覆分開讀取。 |
| [LINE](../che-line-mcp/Sources/CheLineMCPCore/LineService.swift) | 預設 1，匯出 7，唯讀匯出或背景查詢各 5 | 預設只提供 `get_local_status`。`--native` 驗證通過才會再開放 5 項查詢。`--exports` 另有 `search_chat_list` 與 `download_chat_history`。指定來源時或加 `--read-only` 時不提供這兩項。 |

比較使用的舊工作分支基準為 `3568a07`，主分支基準為本機 `origin/main` 的 [`9c94c40`](https://github.com/PsychQuant/che-msg/tree/9c94c40ba02bca278ff623c55671d53117c4cea8)，LINE 為工作區 `0.6.0-dev`（第一個發行版是 `0.12.0`）。CSV 採兩個版本的聯集，同一服務的同名工具只列一次。使用前以目標連線的 `tools/list` 為準。

### 哪些名稱值得統一

| 命名建議 | 功能數 | 做法 |
|---|---:|---|
| 沿用同名 | 11 | 保留 `get_chat`、`send_message` 等名稱，依各伺服器的參數型別與回傳格式轉換。 |
| 相容別名 | 6 | 先保留現有呼叫方式，以下表的名稱提供相同意圖的入口。參數不同時須做明確轉換。 |
| 分開命名 | 12 | 保留單則與批次、聊天室與工作區等差異，避免誤擴大搜尋或寫入範圍。 |
| 專屬保留 | 29 | 例如 Slack 的 `get_thread_replies`、Bot 的 `set_my_commands`。其他服務有相同能力時再加入。 |

| 建議共用名 | 目前的名稱 | 採用前要處理的差異 |
|---|---|---|
| `get_chats` | Slack `list_conversations` | 只列出該工作區已加入且未封存的對話，沒有 Telegram 的 `limit` 參數。 |
| `get_chat_history` | Slack `get_conversation_history` | 轉換 `chat_id` 與 `conversation_id`。保留 `oldest`、`latest` 的字串時戳，明示只含頂層訊息。 |
| `archive_chat_to_markdown` | Slack `archive_conversation_to_markdown` | Slack 以 `ts` 合併，附件只存連結。Telegram 個人版可下載媒體。 |
| `edit_message` | Bot `edit_message_text` | 只支援改文字，保留 Bot 的 `parse_mode`。 |
| `pin_message` | Bot `pin_chat_message` | 保留指定訊息與靜音選項，轉換聊天室 ID 型別。 |
| `unpin_message` | Bot `unpin_chat_message` | 共用入口必須明確傳入 `message_id`，舊入口可維持選填。取消全部釘選另用專屬工具。 |

**最需要先釐清的是 `search_messages`。** Telegram 個人版和 LINE 都要求 `chat_id` 與 `query`。Slack 的[搜尋定義](https://github.com/PsychQuant/che-msg/blob/9c94c40ba02bca278ff623c55671d53117c4cea8/che-slack-mcp/Sources/CheSlackMCPCore/ReadToolSchemas.swift)則以工作區為範圍，接受 `query` 與選填的 `count`。建議在共用介面將後者標成 `search_workspace_messages`，保留 Slack 既有名稱供舊用戶端使用。若呼叫端要求只查單一聊天室，無法確認範圍就應停止。

建議先統一唯讀查詢。傳送與管理操作要先核對身分、目標、參數型別與操作筆數，再提供共用入口。例如 `send_message` 在個人版使用整數 `chat_id`，Bot 宣告字串 `chat_id`，Slack 使用字串 `conversation_id`。沒有相同能力的服務就不提供該工具。

## LINE 實作狀態

**共用規格與實作狀態 · 2026-12-20**　`che-line-mcp` 預設採用 **Path 0**，目標是直接讀取 LINE macOS 版已同步到這台 Mac 的原生資料。另可透過 `--exports` 指定已儲存的文字檔。啟動伺服器、列出工具與查詢時均不開啟或操控 LINE、不連網、不觸發同步，也不修改 LINE 的資料。

**已實作 [Path 0 唯讀介面](../che-line-mcp/Sources/LineLocalReader/NativeReader.swift)。這台 Mac 尚未通過 LINE 原生訊息驗收。** LINE 完全結束後，讀取器找到主資料庫，系統 SQLite 嘗試辨識資料庫結構時回報 `SQLITE_NOTADB`，停在 `file_format`。因此這台 Mac 的原生模式目前只提供 `get_local_status`。在隔離的磁碟 SQLite 上已驗證 5 項核心查詢，另外 4 項身分與關係查詢及 3 項輸出仍只用合成快照測試。詳見[建置與實測結果](../che-line-mcp/README.md)。

**0.6.0-dev 加入單次背景下載。** [#139](https://github.com/PsychQuant/che-msg/issues/139) 原生儲存視窗完成存檔時曾搶走焦點。依更新後的要求，`download_chat_history` 和 `line-capture save` 共用[已載入訊息讀取流程](../che-line-mcp/Sources/LineChatKit/LoadedDownload.swift)，不開儲存視窗。下載只讀已經打開的聊天室，不會自行切換：在 LINE 26.7 按下清單中的一列，LINE 就會跳到前景（[#170](https://github.com/PsychQuant/che-msg/issues/170)）。

## Path 0 的定義與適用範圍

沿用 `che-apple-mail-mcp` 的 `.claude/rules/access-paths.md`（原始討論 `7b86db9`，本機主分支 `367aabb`）與[本機直讀規則](https://github.com/PsychQuant/che-apple-mail-mcp/blob/main/.claude/rules/r-must-direct-db.md)。Mail 的 Path 0 包含 Envelope Index、原始郵件、設定檔和附件快取。對訊息 MCP，也要把資料庫、索引、原生檔案及附件快取一起盤點。編號描述存取方式，工具的讀寫權限另列。

| 路徑 | 共用定義 | `che-line-mcp` 的決定 |
|---|---|---|
| **Path 0** | 直接存取應用程式的本機底層資料 | 第一版只讀已驗證的原生來源。可將結果另存到使用者指定的輸出目錄，不寫回 LINE。 |
| Path 1 | 透過應用程式的 AppleScript 字典或原生自動化介面 | 不呼叫 LINE 代查、補資料或同步。 |
| Path 2 | 透過視窗、選單、鍵盤或剪貼簿操作介面 | `line-background` 僅讀取可見訊息清單。背景下載用 AXPress 選取唯一符合的聊天室，再讀取已載入的片段。舊版互動式 `line-capture` 可送出限定的鍵盤事件。既有 [`che-archive-lines`](../plugins/che-archive-lines/README.md) 使用滑鼠。MCP 查詢不呼叫上述工具。 |
| Path 3 | 透過系統開啟 URL 或喚起應用程式 | 不為了查詢開啟聊天室或分享畫面。 |
| Path 4 | 直接連線到平台伺服器，不經桌面應用程式 | 只供另行設定、明確選用的服務。第一版不使用，讀取失敗也不切換。 |

每個訊息 MCP 在啟動時固定存取策略，呼叫端不能用參數放寬權限。LINE 的原生與匯出檔模式互相獨立，讀取失敗時不切換。每個工具、別名與批次子操作都要登記所需來源及副作用，尚未分類的操作不得執行。若一個工具經過多條路徑，須逐步說明。新增來源或其他路徑前，先補上用途、必要權限、失敗方式與測試。

### 既有證據與待驗證項目

- [#39 的本機檢查](https://github.com/PsychQuant/che-msg/issues/39#issuecomment-5992208844)曾發現各帳號的 `.edb` 及相關檔案，`.edb` 的檔頭不符合一般明文 SQLite 格式。當時只檢查檔案結構，尚未驗證有可用的唯讀介面。不能假定資料表名稱、加密格式或取得檔案權限後就能解讀內容。
- 2026-12-15 另以一般 SQLite 唯讀檢查 macOS 27.3、LINE 26.6.0（4004）的資料表結構。主資料庫、3 個附屬檔和 `AutoSuggest` 共 5 個 `.edb` 均回傳 `SQLITE_NOTADB`。唯一有 SQLite 檔頭的檔案只列出貼圖及表情符號相關的 4 張表。檢查前後，檔案清單、大小、修改時間與檔案編號均相同。
- 同版本的[開源聲明核對結果](../che-line-mcp/README.md#是否需要解密)顯示 LINE 使用 SQLite3-Encryption，並列出 wxSQLite 加密元件。這是應用程式層級的證據。個別資料庫的實際格式、授權解密方式、可讀的資料表和訊息身分仍要分別驗證，不能據此開放查詢工具。
- [合成資料的加密相容性實驗](../che-line-mcp/README.md#合成資料的加密相容性實驗)已確認兩種 wxSQLite3 相容格式在提供原金鑰時能唯讀重開，資料列也能交由 Swift 查詢。兩組在缺少金鑰與使用無關金鑰時皆回報錯誤 26。測試結果不提供原生 LINE 格式或金鑰的證據。
- [#41](https://github.com/PsychQuant/che-msg/issues/41) 原規劃讀取手動匯出的 `.txt`。該檔案只能代表[當時可匯出的內容](https://help.line.me/line/smartphone/pc?contentId=20007388&lang=zh-Hant)，本規格將此方案與原生直讀分開。匯出檔僅供 `--exports` 使用，不作為 Path 0 的輸入、失敗備援或驗收證據。
- 本專案已有 [Telegram 本機讀取器](../che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift)和[快取回應規則](../che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/LocalReaderResponses.swift)。可沿用唯讀、缺漏計數、最新可見訊息時間等做法。Telegram 在 TDLib 被占用時才改讀快取，LINE 從第一次查詢就走本機直讀。

### 先驗證哪些原生來源

以下是驗證順序。尚未確認能從原生資料取得這些欄位及關聯，不能只憑資料檔存在就宣稱支援。

| 候選來源 | 需要確認的資料 | 缺少時的處理 |
|---|---|---|
| 帳號設定與本機資料目錄 | 能將一份原生資料唯一對應到已授權的帳號 | 多帳號不猜預設值。無法確認歸屬時停止，不混讀。 |
| 聊天室索引與訊息儲存區 | 穩定的聊天室及訊息 ID、兩者關聯、排序依據、時間、類型、可讀訊息內文 | 資料受保護、缺少權限或版本不明，各自回報原因。只有索引時不能把摘要當完整訊息內文。 |
| 個人、好友、群組成員資料 | 本人身分、使用者 ID、聯絡人關係、成員名單及其資料日期 | 顯示名稱不能證明身分，歷來發言者不能代表目前成員。 |
| 媒體中繼資料與附件快取 | 已找到 LINE 共用容器的媒體快取。仍需核對每個檔案與來源訊息的關聯、種類、完整性及大小 | 共用容器須有獨立讀取權限，現有診斷不存取。只有縮圖或無法確認歸屬時禁止按檔名猜測或連網下載。 |

只使用已授權且可驗證的唯讀介面。若資料受保護且沒有可用的讀取方式，該項能力維持未驗證，回報 `local_data_unavailable`，不擷取登入金鑰或繞過保護。讀取器不得改動原始資料、修復索引、建立來源端暫存檔或影響已讀狀態。

## 單一聊天室匯出與查詢

`CheLineMCP --setup` 明確要求權限，`--check-accessibility` 只檢查。macOS 27.3 起指定 LINE，詳見[授權流程](../che-line-mcp/README.md#從-mcp-下載聊天室)。啟動、列出工具、呼叫查詢均不操作 LINE 或跳出授權視窗。

| MCP 工具 | 參數 | 行為與界線 |
|---|---|---|
| `download_chat_history` | `{}` 或 `{"chat_title":"讀書會"}` | 取得已打開的聊天室中已載入的訊息。可用完整名稱指定是哪一個。沒有打開時不擷取，也不切換。沒有座標、按鍵、檔名或路徑參數。 |
| `search_chat_list` | `{"query":"小晴"}`，可加 `limit`（預設 20） | 唯讀。用名稱的一部分搜尋 LINE 的聊天清單，回傳名稱、`unique`、`whole_name` 與讀不到名稱的列數。不按、不切換，不回傳訊息。 |

**選取。** 沒有指定時必須只有一個開著的聊天室。指定名稱時，只在開著的聊天室中找名稱完全相同的那一個，主視窗和獨立視窗都算，群組人數不列入比對。沒有開著時回報 `chat_window_not_found`，請使用者打開它、回到原本的 App 後再試一次。名稱本身以「, 5人」這類文字結尾時，先找名稱完全相同的。有兩個以上符合時回報 `chat_ambiguous`。有開著的聊天室讀不到名稱、其他的又都不符時，回報 `chat_title_unavailable`。程式不按清單中的任何一列。LINE 取得前景、使用者自行改選，或指定名稱後又多開一個符合的視窗，都要停止，不提交這次擷取的內容。存檔前會再核對一次。

**涵蓋範圍。** 僅處理尾端最多 256 個已載入的控制項。未知列形成缺口，只保留最後一段可核對的連續訊息。至少三筆、順序與時刻相符且重疊唯一才接續。首次建立會標明 `no_verified_baseline`。若無法接續或辨識不足，回報 `history_gap`、`insufficient_overlap` 或 `ambiguous_overlap`。不自動改用「儲存聊天」。

**回覆及檔案。** 回傳 `created`、`updated` 或 `current`，附 `message_count`、`matched_count`、`added_count`、`skipped_count`。來源為 `line-background`，明示 `partial=true` 及 `complete_history=false`。僅將已確認的片段寫入私有目錄的 `.loaded-history.json`，舊匯出原檔不變。沒有可核對的傳送日期時 `sent_at` 為空值，由 `observed_at` 提供本機取得時間。

### 既有文字匯出與五項查詢

1. 需要另存 LINE 原生文字檔時，使用者可以獨立選用 `line-capture save --guided`、`save --current-panel` 或 `save --choose-folder`。這些互動模式會使用儲存視窗，詳細操作見[匯出說明](../che-line-mcp/README.md#不用程式控制滑鼠匯出)。
2. `CheLineMCP --exports` 查詢預設私有目錄的文字與已確認的背景片段，加 `--read-only` 則只開放查詢。啟動時若指定單一檔案或資料夾的絕對路徑，只查詢該範圍的原始文字檔。查詢不操作 LINE、不使用輔助使用、原生資料庫或網路。
3. 純文字匯出檔回傳 `access_path=export-file`、`source=line-export`、`sync_state=unknown`。成功時 `account_id=exports` 表示本次指定的檔案集合。無法從顯示名稱推斷 LINE 帳號、本人、好友、已讀或成員身分。`timezone_basis=reader` 表示以讀取器的時區解釋原文，`attachments_included=false` 表示檔案不含附件本體。
4. 檔名決定這個集合內的 `chat_id`。同名聊天室的不同檔案不合併。訊息識別碼包含來源、檔案版本與順序，同分鐘的重複訊息仍可分辨。游標僅供同一程序、相同查詢與相同來源版本使用。檔案變更後應重新查詢。
5. `coverage` 為檔案內可解析的起訖時間。`partial`、`partial_reasons`、`skipped_count` 揭露有問題的紀錄。格式不符、缺檔、連結或超出上限分別回傳 `unsupported_export`、`export_missing`、`unsafe_export`、`export_too_large`，不將錯誤當成查無結果。
6. 沒有 `[LINE]` 標頭的 Mac 文字檔以年月日及中文星期開頭。檢查日期與星期是否相符，以 24 小時制 `HH:mm ` 辨識每一筆，保留多行文字。沒有標題時回傳 `title=null`，標題搜尋標記 `title_unavailable`。無法可靠分離發言者名稱時，保留整段文字、標記 `sender_unavailable`，不把可讀紀錄算成跳過。
7. 使用舊版互動式暫存目錄時，若按下儲存後等待逾時，使用本次 `recovery_token` 接續執行 `line-capture save --finish`。只核對專用私有資料夾的唯一新檔，拒絕任意路徑與覆蓋。須完成格式與內容解析、確認新檔並移入正式目錄，才可回報 `saved`。

Telegram 的 30 項基準中，匯出檔模式提供下表前五項查詢。背景下載與聊天清單搜尋是 LINE 專屬的額外工具。其餘 25 項及 `get_local_status` 都不在匯出模式開放。

## 已載入訊息的背景更新

既有的單檔指令 `line-background` 需使用者主動選用，僅處理單一已選聊天室，不切換應用程式或聊天室，不以鍵盤、滑鼠、剪貼簿、捲動或截圖取得資料。只有能核對原檔和目前畫面的接續處，才把新紀錄寫入獨立私有檔案。重複的相同發言依序保留。日期與未讀分隔線不算訊息。遇到未知列，只能在最後一個缺口之後重新建立完整的接續證據。單一訊息或時刻相同不足以接續。多個可能的接續點或無法核對來源均停止。使用方式與驗證進度見[背景更新](../che-line-mcp/README.md#背景更新)。

實機驗收分別記錄唯讀預覽、一次寫入和持續監看。`verify --counts` 的 `trailing_known` 是候選列數。只有 `verification` 為 `matched` 或 `current` 才能採用 `pending`。預覽會在記憶體核對更新檔格式，不建立檔案。只有 `sync` 或 `watch` 確實寫入時，才回報 `added` 正數。

`CheLineMCP --background` 只讀取已落在本機的資料，註冊同樣五項查詢，不啟動擷取。結果標記 `access_path=background-file`、`source=line-background`、`sync_state=unknown`、`partial=true`。這項模式的範圍只涵蓋匯出檔與已核對的可見資料，無從判斷 LINE 是否同步完整。

未核實發送日期的新增紀錄，`sent_at` 必須為空值，另以 `observed_at` 表示本機觀察時間。有顯示時分時可保留 `displayed_time`。`displayed_timezone` 是那個時分所屬的時區，可能與回覆的 `timezone` 不同。日期篩選、排序與範圍統計依據由 `date_basis=export_or_observation` 標示。新增資料後舊游標失效。只需原始匯出資料時，使用 `--exports`。

## Telegram 的 30 個工具逐項對照

| 分類 | 數量 | LINE 的實作條件 |
|---|---:|---|
| 核心查詢 | 5 | 優先驗證 `get_chats`、`get_chat_history`、`search_messages`，再驗證聊天室詳情與名稱搜尋。 |
| 身分與關係 | 4 | 各自驗證帳號、使用者、好友、群組名單的原生來源。 |
| 本機輸出 | 3 | Path 0 提供輸入，另需輸出目錄寫入權限。媒體限已完整快取的檔案。 |
| 驗證與工作階段 | 7 | 本機讀取器只回報資料可讀性，沒有證據時不宣稱線上授權有效。 |
| 改變平台狀態 | 11 | 本機紀錄只能用來定位。未驗證同步、回讀及復原前不提供寫入。 |

前 12 項列入 Path 0 驗證清單，其餘 18 項在第一版不註冊。診斷工具 `get_local_status` 是 LINE 新增的工具，未算入這 30 項。表中輸入取自 Telegram 的[工具定義](../che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift)與[參數檢查](../che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift)。`?` 表示選填，`=值` 表示選填及預設值。LINE 的參數差異見後文。

| Telegram 工具 | Telegram 輸入 | 用途 | LINE 採用 Path 0 時的處理 |
|---|---|---|---|
| `get_chats` | `limit=50` | 列出最近的聊天室 | **核心查詢**，讀取帳號內的聊天室索引，附上最新可見訊息時間。 |
| `get_chat_history` | `chat_id, limit=50, from_message_id=0, since_date?, until_date?, max_messages?` | 依日期或起點讀歷史 | **核心查詢**，依原生聊天室 ID 讀取本機歷史，穩定分頁並標示缺漏。 |
| `search_messages` | `chat_id, query, limit=50` | 在指定聊天室搜尋訊息 | **核心查詢**，搜尋可讀訊息內文，揭露搜尋範圍及無法檢查的筆數。 |
| `get_chat` | `chat_id` | 查聊天室詳細資料 | **核心查詢**，按 ID 取得可確認的聊天室欄位，保留未知值。 |
| `search_chats` | `query, limit=20` | 依名稱搜尋聊天室 | **核心查詢**，搜尋本機標題或已確認的別名，同名聊天室分開列出。 |
| `get_me` | 無 | 查本人資料 | **身分與關係**，只回傳本機能確認的本人資料，不推定仍在線上。 |
| `get_user` | `user_id` | 查使用者資料 | **身分與關係**，依該帳號可見的使用者 ID 查快取，不用暱稱猜人。 |
| `get_contacts` | 無¹ | 列出聯絡人 | **身分與關係**，需要已驗證的好友關係，不能拿聊天對象代替。 |
| `get_chat_members` | `chat_id, limit=200` | 列出群組成員 | **身分與關係**，需要群組成員紀錄，標示可見範圍與資料日期。 |
| `dump_chat_to_markdown` | `chat_id, output_path, max_messages=5000, since_date?, until_date?, self_label=我` | 匯出單一 Markdown 檔 | **本機輸出**，只匯出本機可讀的資料，註明缺漏和來源。 |
| `archive_chat_to_markdown` | `chat_id, output_dir, after_message_id?, since_date?, utc_offset?, max_media_bytes?, retry_media_message_ids?` | 按日增量歸檔並下載媒體 | **本機輸出**，依穩定 ID 合併已快取的訊息和附件，不推進遠端書籤。 |
| `download_message_media` | `chat_id, message_id, output_dir` | 下載單則訊息的附件 | **本機輸出**，只複製能依訊息 ID 核實的完整快取，無檔就回報缺少。 |
| `auth_status` | 無 | 查登入、下一步、錯誤與同步狀態 | **驗證與工作階段**，本機可讀性隨查詢結果回報，無法據此證明登入狀態。 |
| `auth_run` | `phone?, code?, password?` | 依登入狀態執行下一步 | **驗證與工作階段**，沒有登入流程，讀取失敗不觸發登入。 |
| `auth_set_parameters` | `api_id, api_hash` | 設定 Telegram API 憑證 | **驗證與工作階段**，不接受 Telegram API 憑證。 |
| `auth_send_phone` | `phone_number` | 以電話號碼開始驗證 | **驗證與工作階段**，不提交電話號碼。 |
| `auth_send_code` | `code` | 提交一次性驗證碼 | **驗證與工作階段**，不讀取或提交一次性驗證碼。 |
| `auth_send_password` | `password` | 提交兩步驟驗證密碼 | **驗證與工作階段**，不讀取或提交密碼。 |
| `logout` | 無 | 重設本機 Telegram 工作階段，遠端授權仍有效 | **驗證與工作階段**，不變更 LINE 工作階段或清除本機資料。 |
| `send_message` | `chat_id, text, reply_to_message_id?` | 傳送文字或回覆訊息 | **改變平台狀態**，不寫本機寄件佇列，不能承諾送達。 |
| `edit_message` | `chat_id, message_id, text` | 編輯自己送出的訊息 | **改變平台狀態**，不覆寫本機訊息內文。 |
| `delete_messages` | `chat_id, message_ids, revoke=true` | 刪除訊息，指定是否對所有人撤回 | **改變平台狀態**，不刪除快取或以本機刪除代替收回。 |
| `forward_messages` | `chat_id, from_chat_id, message_ids` | 從來源轉傳到目標聊天室 | **改變平台狀態**，不複製本機紀錄來模擬轉傳。 |
| `mark_as_read` | `chat_id, message_ids` | 將訊息標成已讀 | **改變平台狀態**，可另行查證已讀欄位，查詢不得變更已讀狀態。 |
| `pin_message` | `chat_id, message_id, disable_notification=false` | 釘選訊息 | **改變平台狀態**，不改本機釘選狀態。 |
| `unpin_message` | `chat_id, message_id` | 取消釘選 | **改變平台狀態**，不清除本機釘選狀態。 |
| `set_chat_title` | `chat_id, title` | 變更聊天室名稱 | **改變平台狀態**，不改本機聊天室名稱。 |
| `set_chat_description` | `chat_id, description` | 變更聊天室說明 | **改變平台狀態**，不改本機聊天室說明。 |
| `create_group` | `title, user_ids` | 建立群組 | **改變平台狀態**，不新增本機群組紀錄。 |
| `add_chat_member` | `chat_id, user_id` | 加入群組成員 | **改變平台狀態**，不修改成員名單。 |

¹ 基準版本 [`3568a07`](https://github.com/PsychQuant/che-msg/blob/3568a07d8716bda31484734ff23e51e02c2e34f7/che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift) 的 `get_contacts` 不帶參數。後續版本 [`b9e9a9e`](https://github.com/PsychQuant/che-msg/blob/b9e9a9e9a84730e6dc558f1367b3fde4aee7b9bc/che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift) 加入 `limit=200`，上限 10,000。呼叫時以實際連線的 `tools/list` 為準。

### Telegram 後續新增的兩項工具

[主分支 `9c94c40`](https://github.com/PsychQuant/che-msg/blob/9c94c40ba02bca278ff623c55671d53117c4cea8/che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift)已有 32 個工具。以下兩項都會對外傳送資料，LINE 的 Path 0 唯讀版不註冊，也不計入原始 30 項的分類。

| 新增工具 | Telegram 輸入 | 功能 |
|---|---|---|
| `send_document` | `chat_id, paths, caption?, reply_to_message_id?, timeout_seconds=300` | 傳送本機檔案 |
| `send_photo` | `chat_id, paths, caption?, reply_to_message_id?, timeout_seconds=300, compress=true` | 傳送圖片，可選是否壓縮 |

### 官方帳號與個人帳號的界線

[LINE Messaging API](https://developers.line.biz/en/docs/messaging-api/overview/) 以官方帳號收發，文字取自[該帳號收到的事件](https://developers.line.biz/en/docs/messaging-api/receiving-messages/)。[LINE Login](https://developers.line.biz/en/docs/line-login/integrate-line-login/#scopes) 不授予讀取個人對話的權限，[LIFF 傳訊](https://developers.line.biz/en/reference/liff/#send-messages)也有啟動情境與授權限制。不能用上述方式補個人帳號缺漏的歷史，或把本機 ID 直接拿去傳訊。若另做官方帳號工具，應與個人資料分開設定及選用。

## 共用呼叫規則

1. **註冊與傳輸**依 [MCP 工具規格](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)和 [stdio 規格](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports#stdio)辦理。標準輸出只放 JSON-RPC。啟動及 `tools/list` 不做同步、登入或下載。每個工具提供 `inputSchema`，說明必要權限、參數上限與副作用。
2. **工具清單**只列出該版本已驗證的操作。暫時無法讀取已支援的來源時，工具仍保留，呼叫時回報原因。查詢與本機寫檔分開標註，不能因兩者都讀 Path 0 就把寫檔標為唯讀。
3. **識別碼**由平台、帳號或工作區、聊天室和訊息共同定位。呼叫端原樣傳遞，不用顯示名稱代替，不假設 ID 可加減或比較大小。既有 Telegram 介面使用整數，LINE 提案使用字串。暫時的資料列編號不能當成長期書籤。
4. **查詢範圍**必須可辨識。分開回報本次讀取時間、最新可見訊息時間、同步狀態、缺漏及是否還有下一頁。有效的空結果不觸發其他路徑。保留部分可讀的訊息及批次內成功項目，無法確認的欄位填 `null`，不得用預設值捏造身分或已讀狀態。
5. **回應與錯誤**以第一個文字區塊中的 JSON 表達。若另提供 `structuredContent`，兩者內容一致。未知工具或格式錯誤的請求由 JSON-RPC 回報。已知工具執行失敗回傳 `isError: true`，附 `type`、`reason`、`message` 和 `retryable`。禁止把無法讀取解釋成查無資料。
6. **遠端操作**只在平台明確支援且使用者已授權時提供。執行前確認身分和目標。寫入本機成功不能證明遠端已接受，逾時後若結果不明，回報 `unknown`，不得自動重送或改走其他路徑。批次操作逐項回報結果。

**隱私**　即使讀取器離線執行，搜尋與歷史查詢仍會將原文交給 MCP 用戶端。只回傳指定範圍的資料，聊天內容一律視為第三方資料。聊天室清單、錯誤、診斷與歸檔摘要不得夾帶訊息原文、私人路徑或憑證。另存檔案時只回傳使用者授權的輸出位置。

## LINE 第一階段的查詢介面

### 可執行的診斷

呼叫 `get_local_status` 時傳入 `{}`。主機固定來源，工具不接受路徑。預設診斷模式的 `--check` 每個候選檔案最多讀 16 位元組，不查詢內容。確認 LINE 已關閉才開始讀取，若無法確認或讀取途中狀態改變就停止。

| 啟動方式 | 行為 |
|---|---|
| 不加參數 | 只註冊診斷，初始化和列出工具不碰 LINE 資料。 |
| `--verify-native` | 不經 MCP 先驗證原生來源，依序檢查程序狀態、主檔、格式、資料表、授權範圍和測試訊息。失敗回傳 `blocked_at` 和 `reason`，不回傳對話或識別碼。 |
| `--native` | 在啟動 MCP 前進行同一套驗證。通過才開放 `get_chats`、`get_chat`、`search_chats`、`get_chat_history`、`search_messages`。只限同一個帳號、聊天室與來源版本，失敗時只提供診斷。 |

驗證程式逐頁讀取指定測試帳號和聊天室的兩次歷史及一次搜尋，核對唯一測試訊息與順序。直接檔案讀取和 [Swift 主程式借出的授權交易](../che-line-mcp/README.md#在-swift-主程式內使用已授權的唯讀交易)都必須對應到同一個主檔，並通過相同的資料表、帳號和聊天室檢查。借用方式只適用於同程序內已開啟的唯讀交易，命令列和 MCP 都不能傳入連線或金鑰。這台 Mac 沒有接入 LINE 的解密連線。0.3.1-dev 的 `--check` 仍只核對檔頭，回報 `unrecognized_header`。LINE 關閉時的 `--verify-native` 另由系統 SQLite 辨識主檔結構，結果為 `line_state: "closed"`、`blocked_at: "file_format"`、`reason: "sqlite_notadb"`、`can_read_messages: false`。

### 帳號和一致性

- 由主機設定允許讀取的原生資料範圍。查詢只接受已核實的識別碼，不接受資料庫路徑、任意檔名或 SQL。只有一個已確認的帳號時可省略 `account_id`。有多個帳號時需指定本機帳號代號，無法唯一對應時拒絕查詢。
- 每次查詢以同一時間點的唯讀資料快照為準。讀取時若無法保證資料一致，回報暫時無法讀取，不對使用中的 LINE 資料庫加寫入鎖。未確認支援的資料版本，先拒絕解讀受影響的來源。
- 相同內容、相同傳送者、同一時間的兩則訊息仍可能是兩筆，必須依可靠的訊息識別碼區分。若沒有跨次讀取穩定的 ID，須標示有效範圍，停用依賴長期 ID 的歸檔與續讀。

### 最先驗證的三個工具

| 工具 | 必填 | 選填，另共用 `account_id` | 查詢方式 |
|---|---|---|---|
| `get_chats` | 無 | `limit=50`、`cursor` | 依最後一則本機訊息時間由新到舊排列，時間相同時依聊天室 ID 穩定排序。回傳 `chat_id`、`title`、`type`、`newest_cached_at`。 |
| `search_messages` | `chat_id`、`query` | `limit=50`、`since_date`、`until_date`、`cursor` | 搜尋可讀訊息內文，採不分大小寫的字面比對，拒絕空白查詢。若有缺少訊息內文的紀錄，標示搜尋不完整。 |
| `get_chat_history` | `chat_id` | `limit=50`、`from_message_id`、`since_date`、`until_date`、`max_messages`、`cursor` | 預設從最新一則往前讀。指定 `from_message_id` 時從該則之前開始，不含該則。只取得中繼資料時保留該筆，訊息內文填 `null` 並註明原因。 |

`limit` 與 `max_messages` 為 1 到 10,000 的整數。前者限制每頁筆數，後者指定一次呼叫自動翻頁後的總筆數，省略時只回一頁。日期採有效的 `YYYY-MM-DD`，包含起訖兩日，起日不可晚於迄日。依已確定的查詢時區先篩選再取筆數。時區不明且會影響日期判定時，回報 `timezone_unknown`。

搜尋與歷史均由新到舊回傳，時間相同時用已驗證的穩定次序區分。下一頁把 `next_cursor` 原樣傳入 `cursor`，保留帳號、聊天室、查詢與日期條件。`from_message_id` 只用在初次定位，不能與 `cursor` 並用。游標須保留初始查詢的範圍，避免新訊息插入時重複或漏讀。如果原來的範圍已無法重現，回報 `source_changed`。游標未前進時停止，不無限翻頁。

### 如何判讀結果

| 狀況 | 回應與處理 |
|---|---|
| 在可查範圍內無符合項目 | `items: []`、`partial: false`、`next_cursor: null`。只能說本機可查範圍沒有符合的訊息。 |
| 部分訊息無法解讀或缺少訊息內文 | `partial: true`，保留已讀取項目，列出 `partial_reasons` 和 `skipped_count`。即使沒有命中也須揭露缺漏。 |
| 帳號不明或識別碼不符 | 回報 `account_required`、`chat_not_found`、`message_not_found` 或 `invalid_cursor`，不改查另一個帳號。 |
| 未找到原生資料、權限不足、資料受保護、版本不支援 | `local_data_unavailable` 搭配 `store_missing`、`permission_denied`、`protected_store` 或 `unsupported_version`。未知原因保留為 `unknown`。 |
| 無法取得一致快照 | `local_data_unavailable` 搭配 `store_busy`，可稍後重試同一路徑。不得啟動 LINE、要求匯出或改查網路。 |
| 缺少完整附件 | 回報 `media_not_cached`，或在批次中標記該筆，其他成功項目保留。 |

`partial` 只說明本次查詢在指定的本機範圍內有無已知缺漏。`next_cursor: null` 只代表沒有下一頁。兩者都不能用來推論已和伺服器同步。缺乏可靠同步證據時，`sync_state` 一律為 `unknown`。

### 從搜尋結果查閱前後文

以下為合成範例，欄位名稱屬於 MCP 介面，不代表已確認 LINE 資料表的結構。假設 `get_chats` 已列出「讀書會」，將以下資料傳給 `tools/call` 的 `params`。

```json
{
  "name": "search_messages",
  "arguments": {
    "account_id": "a1",
    "chat_id": "c7",
    "query": "集合",
    "since_date": "2026-12-07",
    "until_date": "2026-12-13"
  }
}
```

三個查詢都回傳 `access_path`、`source`、`account_id`、`read_at`、`sync_state`、完整性欄位、`items` 和 `next_cursor`。搜尋和歷史共用訊息格式。`coverage` 表示該聊天室本機可見的最早與最晚訊息時間，中間可能有缺漏，無從確認時填 `null`。

```json
{
  "access_path": "path0",
  "source": "local-cache",
  "account_id": "a1",
  "chat_id": "c7",
  "read_at": "2026-12-14T09:00:00+08:00",
  "sync_state": "unknown",
  "timezone": "Asia/Taipei",
  "coverage": {"first": "2026-12-01T09:05:00+08:00", "last": "2026-12-13T18:30:00+08:00"},
  "partial": true,
  "partial_reasons": ["body_not_cached"],
  "skipped_count": 1,
  "items": [
    {
      "message_id": "m42",
      "sent_at": "2026-12-10T19:08:00+08:00",
      "sender": {"display_name": "小晴", "user_id": null},
      "is_outgoing": null,
      "type": "text",
      "text": "在圖書館東門集合。"
    }
  ],
  "next_cursor": null
}
```

再用同一個帳號和聊天室查當日歷史，必要時翻頁，用 `message_id` 找到該則並檢查後續是否改了地點。若結果仍缺一則訊息內文，就要提醒使用者無法確認是否另有通知。

```json
{
  "name": "get_chat_history",
  "arguments": {
    "account_id": "a1",
    "chat_id": "c7",
    "since_date": "2026-12-10",
    "until_date": "2026-12-10"
  }
}
```

若查詢所需的原生資料受保護，整個查詢無法執行，回傳 `isError: true`。第一個文字區塊中的 JSON 如下。

```json
{
  "type": "local_data_unavailable",
  "reason": "protected_store",
  "access_path": "path0",
  "message": "本機訊息資料受保護，目前沒有可用的唯讀介面。",
  "retryable": false
}
```

## 匯出、歸檔與附件

沿用 [Telegram 單檔匯出](../openspec/specs/telegram-history-export/spec.md)與[增量歸檔](../openspec/specs/telegram-chat-archive/spec.md)的分工。這三項操作的資料都來自 Path 0，只有輸出位置可寫入。

| 操作 | 輸出與完成條件 |
|---|---|
| 單檔匯出 | 篩選後由舊到新寫入 `.md`。回傳路徑、筆數、日期範圍、來源和缺漏，不回傳訊息內文。只有能確認本人身分時才使用「我」。 |
| 按日歸檔 | 依帳號、聊天室、日期分檔。依穩定訊息 ID 合併，重跑不重複。回傳異動檔案、筆數、`complete`、`bookmark_safe` 及中斷原因。 |
| 附件另存 | 只複製已能核實的本機完整檔案，回傳訊息 ID、類型、路徑與大小。批次列出缺少、略過與失敗的項目，不以縮圖冒充原檔。 |

`complete` 只表示要求的本機範圍是否處理完畢。缺少完整同步證據時，依 [Telegram 本機快取歸檔原則](../che-telegram-all-mcp/Sources/TelegramAllLib/ChatArchiver.swift)回傳 `bookmark_safe: false`，不推進遠端書籤。下一次重新比對涵蓋範圍，補入稍後才同步到本機的舊訊息。分頁游標不能當作跨次歸檔書籤。

輸出位置必須在已授權的目錄內，且與 LINE 原生資料隔離。拒絕越界路徑、符號連結與特殊檔案。相同帳號和聊天室同時只允許一個歸檔寫入者，先寫暫存檔再原子替換。目錄權限 `0700`、檔案 `0600`。訊息文字須跳脫可能冒充歸檔錨點的行。

## 實作順序與驗收清單

已建立[獨立 Swift 套件](../che-line-mcp/Package.swift)。[`LineLocalReader`](../che-line-mcp/Sources/LineLocalReader/) 負責本機檢查及已核實快照的查詢與輸出，[`CheLineMCPCore`](../che-line-mcp/Sources/CheLineMCPCore/) 負責工具、參數及存取策略，[`CheLineMCP`](../che-line-mcp/Sources/CheLineMCP/main.swift) 提供命令列檢查與 stdio 伺服器。

1. **驗證原生來源**後才能決定首版工具。記錄 LINE、macOS 和資料格式版本，以及各欄位的來源與可信範圍。用已授權且只含合成訊息的測試帳號，確認可在 LINE 關閉時直接辨識聊天室、同一則訊息和順序。若無法讀取，記錄原因與可用範圍，不能改用文字檔通過驗收。
2. **完成核心查詢**後，再依各來源的驗證結果加入身分、好友、群組及檔案輸出。合成資料可以驗證介面與錯誤處理，本身無法證明能讀取 LINE 的實際原生格式。
3. **改變平台狀態的工具**須另外確認平台支援、必要授權、身分比對、操作後回讀及失敗復原。驗證本機可讀不代表可以寫回。

- [x] 以執行檔完成 stdio 初始化、`tools/list`、`get_local_status`、拒絕未知工具及正常關閉，並核對命令列診斷結果。
- [x] 以隔離的 SQLite 資料庫驗證唯讀連線、資料表辨識、帳號與聊天室隔離、來源替換、測試訊息核對和驗收後工具清單。
- [x] 確認 LINE 執行中、無法確認程序狀態及中途重開時不傳回訊息，並在 LINE 關閉後實測主檔格式。
- [x] 核對每個已註冊工具的來源、權限與副作用。未分類工具在任何來源讀寫前遭到拒絕。
- [x] 以合成快照測試同名聊天室、重複 ID、同秒連發、單筆分頁及帳號隔離。
- [x] 以合成快照確認搜尋及歷史的 ID 一致。測試日期邊界、未知時區、空白查詢，以及筆數 0、1、10,000、10,001。
- [x] 以測試檔案與合成快照測試空結果、部分訊息內文缺漏、權限不足、版本不明、快照變更與過期游標。
- [x] 以合成快照測試完整附件、僅有縮圖、檔案缺失、同名附件、重跑及補入較舊的訊息。
- [ ] 在 LINE 關閉、沒有網路時，用已授權的原生測試帳號完成兩次歷史查詢和一次搜尋，核對同一則訊息的 ID、內容、順序及來源未變更。驗證 Path 1 至 4 呼叫次數為零，沒有觸發已讀。
- [ ] 發行前補上安裝、資料範圍、停用與移除說明。測試及版本庫不得包含真實對話。發行執行檔時依 [#41 的發布決定](https://github.com/PsychQuant/che-msg/issues/41#issuecomment-6387838671)完成 Developer ID 簽章、Apple 公證並附上 `.sha256`。
