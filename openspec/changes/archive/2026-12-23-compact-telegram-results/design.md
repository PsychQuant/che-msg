## Context

#100 的 Diagnosis 與 2026-10-31 的 Decision comment 定下範圍：本 change 做 B2、C 兩項不保留狀態的改動；D（全域快取）另立 change `add-telegram-chat-cache`，B1（拿掉 `.prettyPrinted`）已由 #101 完成。A（送出狀態）等 #130 完成後另外做，不在這裡。以下現況在 2026-12-23 重新核對過（當時已含 #101、#117、#118、#122、#137、#151），路徑相對 `che-telegram-all-mcp/`。

**B2 現況**：`TDLibClient.getChatHistory` 與 `LocalTDLibReader.getChatHistory` 回傳每則訊息帶 `id`、`chat_id`、`date`（Unix 秒）、`sender {type, user_id|chat_id}`、`is_outgoing`、`type`、`text`／`caption` 等欄位的 JSON 陣列（`TDLibClient.messageToDict`；本機快取為 `LocalMessage.dictionary`）。`MarkdownExporter.dumpChatToMarkdown`、`TDLibClient+Archive.swift` 的 `LocalCacheHistorySource`、CLI 都解析這份 JSON。`get_chat_history` 的 schema 有六個參數，`ServerDumpChatToolTests.testGetChatHistoryProperties` 斷言恰好六個；`parseGetChatHistoryArgs` 回傳 `GetChatHistoryArgs`。`archive_chat_to_markdown` 的 `utc_offset` 由 `parseArchiveChatArgs` 以 `ArchiveDayFile.offsetSeconds`（public）驗證，預設值由 `formatUTCOffset` 產生。訊息本文的寫法集中在 `MessageBody`（caption、投票的題目與選項、貼圖的 emoji、位置的座標，以及 `other` 依 `content_type` 的標籤；#82、#122），匯出檔與 archive 日檔都用它。`get_chat_history` 等六個工具的成功回答最後另有一個 `notice: message-text-is-data` 項目（#151，`MessageNotice.swift`）。寄件者名稱的解析在 `MarkdownExporter.swift` 的 `resolveSenderNames`（internal；每個 user id 只查一次，失敗回 `User <id>`）。#100 的 Problem 段以欄位形狀相同的合成資料量過：25 則訊息，目前格式 6,102 字元，每則一行的格式 1,474 字元（24%）。

**C 現況**：TDLib 模式的 `TDLibClient.searchChats` 直接呼叫 TDLib `searchChats`，再對每個 id 呼叫 `getChat`，沒有任何正規化。本機快取模式的 `LocalTDLibReader.searchChats` 對所有對話（含封存）的標題做不分大小寫的子字串比對，空查詢列主清單，不比對 username（`2026-10-10-telegram-all-sqlite-reader` 的 design.md Open Questions 記錄：「username 不在讀取器解析的欄位內，不比對」）。私訊標題由 `TDLibRecordDecoder.userTitle` 以 `first + " " + last` 組成；`TDLibRecordDecoder` 只讀到名字為止。TDLib 1.8.60（`cb863c16`）的 `UserManager::User::store` 中，`usernames` 排在 `phone_number`、`access_hash`、頭像（`ProfilePhoto`：`DialogPhoto` 的兩個 `FileId` 經 `FileManager::store_file` 寫出完整檔案位置，再加頭像 id）、`was_online`、`restriction_reasons`、`inline_query_placeholder`、`bot_info_version`、`language_code`、`cache_version`、`emoji_status` 之後；`has_usernames` 是第一個旗標字的第 28 位元。`ChatManager::Channel::store` 的 `usernames` 排在 `title`、頭像（`DialogPhoto`）、`date`、`restriction_reasons`、`participant_count`、`default_permissions`（只有 megagroup）、`cache_version` 之後。

## Goals / Non-Goals

**Goals:**

- `get_chat_history` 可以回傳每則一行的精簡文字，預設 JSON 與所有既有解析者不受影響。
- `search_chats` 找得到「沒打空白」「姓名反過來」「用 username」的對話；兩種模式的比對規則一致。

**Non-Goals:**

- 全域快取 `~/.che-msg/telegram/<帳號>/`、別名、「上次讀到哪」：另一個 change `add-telegram-chat-cache`。
- 送出狀態（`sending_state`、`wait_for_ack`、capability `telegram-message-send`）：等 #130 之後。
- telegram-bot（Clarity Surface 回答 4）。
- 改變預設輸出：`format` 預設 `json`。
- 改 `search_messages`、`get_chats`、`dump_chat_to_markdown`、`archive_chat_to_markdown` 的輸出。
- 呼叫端的流程（`telegram-messaging` skill 的建議步驟與預設讀取筆數）：#100 的 Residue，留給呼叫端。
- plugin 的 skill 表格與 wrapper 的 `DESIRED_VERSION`：見決策「本 change 不更新 plugin 與 binary pin」。
- 讓 TDLib 模式在 TDLib 有結果時也套用新規則，或讓補比對涵蓋群組與頻道。

## Decisions

### 精簡格式在 MCP 層轉換，函式庫 JSON 不變

`format: "lines"` 由 `CheTelegramAllMCPCore` 的新檔 `HistoryLines.swift` 從 `getChatHistory` 回傳的 JSON 字串轉出，兩種模式共用。理由：`MarkdownExporter`、`LocalCacheHistorySource`、CLI 解析這份 JSON，在函式庫刪欄位會讓它們壞掉（#100 Diagnosis）。不採用：在 `TDLibClient.getChatHistory` 加參數直接產生文字（要讓函式庫多一種輸出形狀，CLI 與 archive 都不需要）。

### `lines` 每行的欄位與跳脫規則

每行 `<id> <time> <direction> <body>`，順序與 JSON 陣列相同（TDLib 的順序，最新在前），以單一 LF 分隔、結尾不加 LF。時間 `YYYY-MM-DDTHH:MM:SS±HH:MM`；沒有日期寫 `-`。方向 `in`／`out`，沒有 `is_outgoing` 寫 `?`（本機快取無法解析的訊息）。本文：文字訊息是 `text`；其他由 `MessageBody` 以標籤 `[<type>]` 寫出，與 archive 日檔同一套細節（caption、投票選項、貼圖 emoji、座標、`other` 依 `content_type`），只是沒有媒體連結。原稿只寫 `[<type>]` 加 caption，早於 #117、#122：照原稿的話 `other` 會丟掉 `content_type`，讀的人不知道那是什麼。本文與名稱裡的換行寫成 `\n`、反斜線寫成 `\\`，保證一則一行。換行除了 CR LF、LF、CR，也包括 VT、FF、NEL、U+2028、U+2029：有些讀者會在這些字元斷行，別人就能用一則訊息偽造出另一行（#151 的同一類顧慮）。不採用：改成最舊在前（順序改變會讓 `from_message_id` 分頁的語意與 JSON 不一致）；在本文中省略非文字訊息（呼叫端會看不到有照片）。

### 群組發言者用顯示名稱，第一行列對照

依 Decision comment：群組（basic group、supergroup，以及判斷不出類型的對話）裡每則非 `out` 的訊息寫 `<顯示名稱>: `；第一行 `senders: <JSON 物件>` 把用到的名稱對到發言者 id（使用者是 `user_id`、以對話身分發言的是 `chat_id`，後者為負數，兩者不會混淆）。JSON 物件用 compact、sorted keys，名稱含任何字元都能無歧義地解析。私訊、秘密對話、頻道不寫發言者、不查名稱。同名的兩個發言者都改寫成 `<名稱> (<id>)`；改寫後又與第三人自取的名稱相同時，相同的那些再加一次自己的 id，直到各不相同（名稱是別人自己取的，JSON 物件的 key 不能重複）。沒有發言者資訊的訊息（本機快取解不出來的記錄）不寫名稱。對話類型在 TDLib 模式來自 `TDLibClient.getChat` 的 `type`；本機快取來自快取的對話記錄。判斷不出類型時當作群組處理，多給資訊而不是少給。不採用：只寫 user id（Decision comment 選了顯示名稱）；每行同時寫名稱與 id（比對照表長）。

### 發言者顯示名稱的規則只有一份

把 `MarkdownExporter.swift` 裡「名與姓以空白相接、兩者皆空或查詢失敗時 `User <id>`」的規則抽成函式 `senderDisplayName(firstName:lastName:userId:)`，`resolveSenderNames` 改用它（行為不變，`MarkdownSenderResolveTests` 照常通過）。TDLib 模式的 `lines` 由 `MarkdownExportSource` 的擴充方法 `senderContext(chatId:userIds:chatIds:)` 查詢：先以 `getChat` 取對話類型，需要寫發言者時才以 `getUser` 取使用者名稱（每個 id 一次，只查不是 `out` 的訊息的發言者）；以對話身分發言者用 `getChat` 的 `title`，每個 chat id 一次，發言者就是這個對話本身時沿用已取得的標題，失敗寫 `Chat <id>`。資料來源是既有的 protocol，測試可以換成計數的替身。

### 本機快取的發言者名稱與對話類型由 `LocalCacheReading.senderContext` 提供

`LocalCacheReading` 新增 `senderContext(chatId:userIds:chatIds:) throws -> SenderContext`（與其他讀取方法一樣是同步的）。`SenderContext` 是兩種模式共用的型別：對話類型（`private`、`basic_group`、`supergroup`、`channel`、`secret`，判斷不出時為 nil）、使用者顯示名稱（以 `senderDisplayName` 產生，快取沒有記錄時為 `User <id>`）、對話標題（沒有時不列），以及唯一一份「哪些對話類型不寫發言者」的規則。這些類型的對話，讀取器不查名稱。函式庫只提供查詢，格式化仍在 MCP 層。不給預設實作：`LocalTDLibReader` 之外的四個測試替身（`ToolRoutingTests.FakeReader`、`ArchiveToolTests.PagingReader`、`RunAnswersBeforeExitTests.ExportReader`、`LocalCacheArchiveTests.StrictReader`）逐一補上，避免真正的實作漏掉時被預設值蓋住。

轉換的入口只有一個：`historyAnswer(_:_:senderContext:)`，`json` 時原樣交回、不呼叫 `senderContext`；`lines` 時先挑出需要名稱的發言者，空歷史也不查詢，再以 `senderContext` 取得資料。兩種模式只差在這個 closure。解析不出 JSON 陣列時丟出錯誤，不回空字串：空字串的意思是「沒有訊息」。

### `utc_offset` 只決定 `lines` 的時間顯示

`get_chat_history` 新增 `utc_offset`，格式與驗證沿用 `archive_chat_to_markdown`（兩個工具共用同一個參數檢查 `utcOffsetArg`，底下是 `ArchiveDayFile.offsetSeconds`；預設以 `formatUTCOffset` 產生 server 當下的 offset）。它只在 `format: "lines"` 時被接受；搭配 `json` 或格式錯誤都回錯誤並點名 `utc_offset`，與既有參數「型別錯就點名拒絕」的慣例一致。`since_date`／`until_date` 照舊以 server 的時區解讀（`parseISODate`），不受 `utc_offset` 影響：改它會改變既有呼叫回傳哪些訊息。不採用：`json` 時默默忽略 `utc_offset`（呼叫端會以為時間被換算了）。

### 名稱比對規則集中在 `ChatNameMatch`

新檔 `Sources/TelegramAllLib/ChatNameMatch.swift`：一個純函式，輸入查詢、標題、對話類型、名與姓（可能未知）、username 清單（可能未知），回傳是否符合；正規化為去掉所有 Unicode 空白、不分大小寫比對（`String.range(of:options: .caseInsensitive)`，與現行本機快取比對同一種）。username 比對前去掉查詢開頭的一個 `@`。兩種模式都呼叫它，規則只寫一次、可以離線完整測試。不採用：把查詢拆成詞逐一比對（中文名字沒有空白可拆，「王小明」拆不出「王」與「小明」）。

### 本機快取 username 依 TDLib 1.8.60 記錄格式解碼

Decision comment 要求本機快取模式也比對 username；做法是讓 `TDLibRecordDecoder` 讀到 `usernames` 為止。

**成本（讀過的原始碼）**：TDLib `cb863c16`（`TDLibFramework` 的 `td` 子目錄，`project(TDLib VERSION 1.8.60)`）。`td/telegram/UserManager.cpp` 的 `UserManager::User::store`：兩個旗標字之後依序是 `first_name`、`last_name`、`phone_number`、`access_hash`、`photo`、`was_online`、`restriction_reasons`、`inline_query_placeholder`、`bot_info_version`、`language_code`、`cache_version`、`emoji_status`，然後才是 `usernames`（`has_usernames` 為第一個旗標字的第 28 位元）。`photo` 是 `ProfilePhoto`，依 `td/telegram/DialogPhoto.hpp` 寫出旗標、`small_file_id` 與 `big_file_id`、minithumbnail、頭像 id；每個 `FileId` 經 `td/telegram/files/FileManager.hpp` 的 `FileManager::store_file` 寫出儲存類型與完整檔案位置（`Remote` 時是 `td/telegram/files/FileLocation.h` 的 `FullRemoteFileLocation`，含照片的 `PhotoSizeSource`），長度不固定。`td/telegram/ChatManager.cpp` 的 `ChatManager::Channel::store` 同樣在 `title` 之後先寫 `DialogPhoto`、`date`、`restriction_reasons`、`participant_count`、megagroup 的 `default_permissions`、`cache_version`，再寫 `usernames`（第 28 位元）。`usernames` 本身依 `td/telegram/Usernames.h` 的 `Usernames::store`。也就是說，要拿到 username，必須先解開頭像的檔案位置格式，這比讀取器目前解碼過的任何記錄都複雜。

**做法**：依各結構的 parse 函式（`UserManager::User::parse`、`ChatManager::Channel::parse`、`FileManager::parse_file`、`FullRemoteFileLocation::parse`，以及 `restriction_reasons`、`emoji_status`、`default_permissions` 的 parse），含版本條件。檔案儲存類型只實作 `Empty` 與 `Remote`，`Remote` 只實作照片位置（頭像記錄會出現的形式）。旗標說沒有 usernames 時直接回空清單、不往下解。以 parse 函式為準時，store 摘要看不到的分支也要處理：舊版只存一個 username 的旗標（使用者第 9 位元、頻道第 10 位元）、舊的限制說明字串（第 11 位元）、使用者第 18 位元未設時的兩個聯絡狀態字、版本 10 之前 `access_hash` 是否存在看第 0 位元。解碼集中在 `Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder+Usernames.swift`，跳過頭像的程式獨立成 `Sources/TelegramAllLib/LocalReader/TDLibPhotoSkipper.swift`。

**後備**：沒有實作的分支或位元組不足，一律拋錯，不猜 username；解出來的字串不是 1 到 32 個英文字母、數字或底線時也當作解不開，讀錯位置時不會變成假的 username；同一筆記錄在一次搜尋中只計一次；該對話仍以標題與姓名比對，並計入搜尋結果來源說明的無法解析筆數（與 `search_messages` 計入掃過但無法解析的訊息同一個慣例）。

**可單獨捨棄**：這部分是 tasks 第 5 組，排在最後，其他任何任務都不依賴它；spec 上對應獨立的需求「Local-cache search matches usernames」。若維護者在 apply 時決定不做，刪掉第 5 組與該需求，並把「Local-cache search applies the matching rule」裡「Active usernames SHALL be compared only as "Local-cache search matches usernames" defines」一句改為本機快取不比對 username。如此本機快取模式就和現在一樣不比對 username，只比對標題（以及本 change 加入的去空白與反向姓名）。

### TDLib 模式只在 `searchChats` 回空時補比對已知私訊

依 Decision comment：先照舊呼叫 TDLib `searchChats`；有結果就直接回傳。回空且正規化後的查詢非空時，讀主清單與封存清單各前 500 個對話（TDLib `getChats`，`chatListMain` 與 `chatListArchive`），只取私訊與秘密對話，以 `getUser` 取名、姓與 active usernames，交給 `ChatNameMatch`；結果依清單順序（主清單在前）、去重、截到 `limit`。某個使用者讀不到時只比標題。500 是估計值：涵蓋一般帳號的常用對話，`getChats`／`getChat`／`getUser` 讀的是 TDLib 記憶體中的資料；補比對的耗時沒有量過：要在真的帳號上才量得到，本 change 只做離線測試，500 因此仍是估計值。補比對的流程寫成 `ChatNameMatch.swift` 的 `findChats`，經 `ChatSearchSource` 向 TDLib 取資料，測試給它替身；`TDLibClient` 的實作在 `TDLibClient+ChatSearch.swift`。湊滿 `limit` 就不再往下讀。不採用：每次都同時跑 TDLib 搜尋與補比對（多數查詢 TDLib 已找得到，回答會無謂變慢）；補比對也涵蓋群組（Decision comment 只要求私訊）。

### 本 change 不更新 plugin 與 binary pin

`plugins/che-telegram-mcp` 的 wrapper 以 `DESIRED_VERSION` 釘住已發布的 binary；在新 binary 發布前就把新參數寫進 `telegram-messaging` skill，使用者會被引導呼叫還不存在的參數。skill 的工具表、plugin 版號與 pin 在發布含本 change 的 binary 時一起更新。本 change 只更新 `che-telegram-all-mcp/README.md` 的工具說明與 `che-telegram-all-mcp/CHANGELOG.md` 的 Unreleased。

## Implementation Contract

**行為**

- `get_chat_history`：參數變為八個（新增 `format`、`utc_offset`），只有 `chat_id` 必填。`format` 省略、null 或 `json` 時，結果與目前逐字相同。`format: "lines"` 時第一個內容項目是 `telegram-history-export` 的「`get_chat_history` line format」定義的文字；之後的內容項目（本機快取來源說明或 `sync: not-synced` 說明，以及最後的 `notice: message-text-is-data`）與 `json` 相同。TDLib 模式與本機快取模式都支援。
- `search_chats`：本機快取模式依 `telegram-chat-search` 的規則比對標題、反向姓名與 username；TDLib 模式只在 TDLib 回空時對私訊與秘密對話補比對。回傳的對話物件欄位不變。
- 工具總數維持 32 個；TDLib 被別的 process 佔用時的分流不變。

**介面與資料形狀**

- `GetChatHistoryArgs` 增加輸出格式（`json`／`lines`）與 `lines` 用的 offset 秒數；`parseGetChatHistoryArgs` 負責驗證並在讀取任何資料前拒絕錯誤參數。
- `TDLibClient.searchChats(query:limit:)` 簽名不變，內含補比對。
- 新增 public：`MarkdownExportSource.senderContext(chatId:userIds:chatIds:)`、`LocalCacheReading.senderContext(chatId:userIds:chatIds:)`、`SenderContext`，以及 `messageLineBody(_:)`（`MessageBody` 以 `[<type>]` 為標籤的入口）。新增 internal：`ChatNameMatch`、`ChatNames`、`findChats`、`ChatSearchSource`（只有 `TDLibClient` 與 `LocalTDLibReader` 使用）；測試以 `@testable import TelegramAllLib` 存取，與既有的 `LocalReaderToolTests` 相同。
- `lines` 範例（私訊）：`5242880 2025-10-09T16:53:20+08:00 in hello`；（群組）首行 `senders: {"Ada Lovelace":1001,"Bob Chen":1002}`。

**失敗模式**

- 參數錯誤：`errorResultFromParse` 的 `Error: <訊息>`，訊息點名參數；在呼叫 TDLib 或讀快取之前發生（`preflightArgumentError`）。
- `lines` 的發言者查詢失敗：不讓呼叫失敗，名稱改為 `User <id>`／`Chat <id>`。
- `lines` 在 TDLib 模式查對話類型（`getChat`）失敗：回 TDLib 錯誤（同一個對話的 `getChatHistory` 也會失敗）。
- username 解碼失敗：該對話仍以標題與名字比對，來源說明的無法解析筆數加一；不猜測 username。
- TDLib 補比對中 `getUser` 失敗：該對話只比標題；`getChats` 失敗：回 TDLib 錯誤。

**驗收**

- `swift test --skip E2ETests`（`che-telegram-all-mcp/`）全部通過，包含：
  - `HistoryLinesTests`：spec 的私訊、群組、顯示名稱表、無日期／方向、空結果、跳脫、標籤、查詢次數等範例逐一成立；`json` 結果與未帶 `format` 時逐字相同。
  - `ParseGetChatHistoryArgsTests`：`format`、`utc_offset` 的接受與拒絕。
  - `ServerDumpChatToolTests.testGetChatHistoryProperties`：八個參數、只有 `chat_id` 必填；`CheTelegramAllMCPTests.testToolCount` 仍為 32。
  - `ToolRoutingTests`：本機快取模式的 `format: "lines"` 回三個內容項目，第二個是來源說明、最後一個是 #151 的 notice；參數錯誤在本機快取模式也被拒絕。
  - `LocalReaderLinesTests`：以快取資料產生的行格式與 `senderContext`。
  - `ChatNameMatchTests`：spec 的比對表逐列成立。
  - `LocalReaderToolTests`：既有的 `testSearchChatsMatchesTitlesCaseInsensitivelyIncludingArchived` 不改斷言照常通過；新增反向姓名、去空白、純空白查詢的案例。
  - `LocalReaderUsernameTests`（tasks 第 5 組）：手工組出的使用者與頻道記錄（無頭像、有 `Remote` 頭像、旗標說沒有 usernames、無法解碼的分支）得到預期的 username 或 `Undecodable`；搜尋的無法解析筆數符合 spec。
- 只有離線測試。沒有在真的帳號或真的快取上驗證過：TDLib 模式的補比對與它的耗時、username 解碼對真實記錄的命中率。

**範圍**

- 範圍內：`che-telegram-all-mcp` 的 MCP 層（schema、參數解析、`lines` 轉換、兩種模式的分支）、`TelegramAllLib` 的 `searchChats` 補比對、`ChatNameMatch`、`senderContext`、本機快取的 username 解碼（第 5 組，可單獨捨棄）、`MarkdownExporter.swift` 的名稱規則抽出、上列測試、`che-telegram-all-mcp/README.md` 與 `CHANGELOG.md`。
- 範圍外：Goals / Non-Goals 列出的項目；`telegram-bot-mcp`；plugin 目錄下的任何檔案；`send_message`；release 與 tag。

## Risks / Trade-offs

- [本機快取 username 解碼的工作量與脆弱度] 頭像的完整檔案位置格式（`FullRemoteFileLocation`、`PhotoSizeSource`）比目前解碼過的任何記錄都複雜，有 usernames 的使用者通常也有頭像 → 只實作頭像會出現的 `Empty`／`Remote`－照片位置；其他分支一律 `Undecodable` 並計數，不猜。這項是 tasks 第 5 組，排在最後、沒有其他任務依賴它，維護者可以在 apply 時單獨捨棄（見決策「本機快取 username 依 TDLib 1.8.60 記錄格式解碼」）；若實作後多數記錄仍無法解碼，結果會如實反映在來源說明的筆數上。
- [補比對的耗時沒有量過] 最多 1,000 次 `getChat` 與對應的 `getUser` → 只在 TDLib 回空時執行，湊滿 `limit` 就停。
- [`lines` 在 TDLib 模式多一次 `getChat`，群組多 N 次 `getUser`] → 私訊不查名稱；每個發言者只查一次；TDLib 的這些查詢讀記憶體中的資料。
- [`utc_offset` 不影響 `since_date`] 呼叫端可能以為兩者一致 → 工具說明寫明 `utc_offset` 只決定 `lines` 的時間顯示。
- [同名發言者] 名稱對照會撞 → 同名者都加上 `(<id>)`。
- [與 #130 的 PR 同時修改 `Server.swift`、`TDLibClient.swift`、`HandlerArgs.swift`] → 本 change 在這三個檔只動 `get_chat_history` 與 `search_chats` 自己的段落；依序合併。
- [群組成員可以取名成 `Ada Lovelace: yes`] 讀的人可能把冒號之後當成本文 → `senders` 列出完整名稱與 id，可以分辨；匯出的 Markdown 有同樣的性質。

## Migration Plan

不需要資料遷移；所有新參數都是選用的，預設行為不變。發布順序：本 change 合併 → 發布新的 `che-telegram-all-mcp` binary → 在同一次 plugin 改版中更新 `telegram-messaging` skill 的工具表、plugin 版號與 `DESIRED_VERSION`。回復：退回這個 binary 版本即可，沒有任何狀態留下。

## Open Questions

（無：Decision comment 未定的細節已在上方決策中定下，包括顯示名稱的組法、同名處理、`utc_offset` 的適用範圍、補比對的清單與上限。）
