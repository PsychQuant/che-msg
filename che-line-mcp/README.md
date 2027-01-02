# che-line-mcp

**這個伺服器查詢本機的 LINE 聊天記錄，也能在背景擷取已打開的聊天室。** `download_chat_history` 讀取已經在 LINE 裡打開的聊天室，取得已載入的訊息。可用完整名稱指定是哪一個，不會自行切換。若有能唯一核對的舊檔，只新增後續訊息。僅保證畫面提供的片段，無法保證完整歷史。預設不加參數仍為 Path 0 診斷，這台 Mac 尚無法直接讀取原生對話。見[授權和使用方式](#從-mcp-下載聊天室)。

## 取得執行檔

需要 macOS 15 以上。

- **在 Claude Code 使用**：安裝 [che-line-mcp 外掛](../plugins/che-line-mcp/README.md)。它會下載 `CheLineMCP` 到 `~/bin` 並核對 sha256，不需要建置。
- **在其他 MCP 用戶端使用**：從 che-msg 的發行版取得 `CheLineMCP`，做法見外掛說明的[手動安裝](../plugins/che-line-mcp/README.md#手動安裝manual-install)。第一個提供它的發行版是 v0.12.0。
- **自己建置**：照下一節的步驟。`line-capture` 和 `line-background` 不在發行版裡，只能自己建置。

本文的 `.build/release/CheLineMCP` 是自己建置的執行檔。使用下載的執行檔時，換成 `~/bin/CheLineMCP`。

## 查詢已匯出的文字檔

建置需要 Swift 6。編譯需包含 macOS 27.3 或更新版本的 SDK，以支援單一 App 授權。在專案根目錄建置三個獨立的執行檔。

```sh
cd che-line-mcp
swift build -c release --disable-automatic-resolution
```

建置後可在 `che-line-mcp/` 執行 `python3 -B Tools/package_plugin.py`，在 `.build/` 產生本機 Claude Code 外掛壓縮檔，僅包含外掛、正式版執行檔與授權說明。安裝與使用方式見 [che-line-mcp 外掛](../plugins/che-line-mcp/README.md)。

已有 LINE 匯出檔時，只需將 `CheLineMCP` 加入支援 stdio 的 MCP 用戶端。把 `command` 與第二個參數換成自己的絕對路徑。只想查一個聊天室時，直接指向那份檔案。

```json
{
  "mcpServers": {
    "che-line-exports": {
      "command": "/absolute/path/to/che-msg/che-line-mcp/.build/release/CheLineMCP",
      "args": ["--exports", "/absolute/path/to/chat.txt"]
    }
  }
}
```

查詢預設私有資料夾的匯出檔與已確認的背景片段時，將 `args` 改成 `["--exports", "--read-only"]`。若改用自訂資料夾，只會讀取該層非隱藏的 `.txt`，請勿指向整個下載目錄。五項查詢都不需要 LINE 正在執行、輔助使用權限或網路。查詢結果會交給呼叫它的 MCP 用戶端，使用前請確認該用戶端可以接收這些私人資料。

| 工具 | 用法 |
|---|---|
| `get_chats` | 傳入 `{}`，取得各檔案的 `chat_id` 和已知標題。沒有標頭時，`title` 為 `null`。 |
| `search_chats` | 傳入 `{"query":"讀書會"}` 依標題找聊天室。 |
| `get_chat` | 傳入上一步取得的 `chat_id`，確認聊天室。 |
| `get_chat_history` | 傳入 `chat_id`，可搭配 `since_date`、`until_date`、`limit` 或 `cursor`，由新到舊讀取。 |
| `search_messages` | 傳入 `chat_id` 和 `query`，在該檔案內依字面搜尋，可限制日期。 |

如果只有一份匯出檔，可要求「在唯一的 LINE 匯出檔搜尋『集合』，只列出找到的日期」。若有多份，先用 `get_chats` 確認 `chat_id`。同名聊天室會分開列出。不同檔案的內容不自動合併。檔案內容更新後，請從第一頁重新查詢。

[讀取器](Sources/LineLocalReader/ExportReader.swift)接受兩種 UTF-8 文字檔。

- **Mac 無標頭格式**以日期與星期開頭，例如 `2026.12.14 星期一`。每筆以 `HH:mm ` 開頭，其他行併回前一筆，日期必須與星期相符。發言者與內文共用一個欄位，所以 `text` 保留整段字串，`sender.display_name` 為 `null`。歷史與搜尋會標示 `sender_unavailable`，照樣可以搜尋原文。標題搜尋遇到無標題的檔案會標示 `title_unavailable`。
- **有標頭格式**以 `[LINE]` 開頭，支援 24 小時制、上午／下午、定位字元及雙引號包住的多行文字。只靠空白無法確定姓名分界時會保留完整文字。

`partial` 表示有欄位或紀錄無法完整辨識，請搭配 `partial_reasons` 和 `skipped_count` 判讀。Mac 文字中若有一行剛好符合時間或日期格式，可能被辨識為新紀錄或日期。筆數表示可解析的時間紀錄，可能包括系統事件。每份檔案上限 32 MiB、40 萬行、10 萬則訊息，每個資料夾最多 256 份，合計 64 MiB。連結、非本人擁有、無法辨識或無可讀訊息的檔案會使整次查詢停止。

結果會標明 `line-export`。日期依讀取器所在時區解釋，已經和 LINE 畫面核對過的檔案除外（見[換時區](#換時區)）。文字檔沒有附件本體，也不能證明訊息已完整同步。[LINE 官方說明](https://help.line.me/line/smartphone/pc?contentId=20007388&lang=zh-Hant)指出，電腦版僅能儲存當下聊天室可顯示的訊息。

## 背景更新

此節說明原有的 `line-background` 指令及 `--background` 單檔模式。若要直接從 MCP 擷取與查詢已載入的訊息，請看[從 MCP 下載聊天室](#從-mcp-下載聊天室)。兩種模式各有自己的更新檔。

**實機驗證進度**　LINE 26.6.0 在背景時，`line-background verify --counts` 和 `line-background verify` 已在同一個測試聊天室取得一致的 `matched` 結果，並在記憶體確認可新增的紀錄。檢查前後 LINE 均留在背景，原始匯出檔未修改。這次只驗證到唯讀預覽。實機增量存檔與持續監看仍待驗證。需要 LINE 當下可匯出的完整文字檔時，請使用下方的[引導匯出](#不用程式控制滑鼠匯出)。

`line-background` 只使用 macOS 輔助使用的讀取功能。它不啟動應用程式、不開選單、不移動滑鼠、不送按鍵、不捲動、不讀剪貼簿，也不讀取聊天輸入框。它只看目前已載入的訊息清單，無法取得未載入的訊息或同時更新其他聊天室。

### 離線測試

若只要測試流程，可以在 `che-line-mcp/` 執行以下指令。測試在暫存資料夾產生合成對話，透過模擬訊息清單驗證更新、重讀、暫停、來源替換與唯讀查詢。測試不會讀取桌面或啟動 LINE。

```sh
swift test --disable-automatic-resolution --filter 'SyncTests|InspectionTests|MessagePaneTests|BackgroundUpdateTests|BackgroundServiceTests'
```

### 操作方式

1. 準備同一聊天室的 LINE 原始匯出檔。若 `~/Library/Application Support/che-line-mcp/exports/` 只有一個文字檔，可以省略檔案參數。有多份時，請把同一份 `.txt` 絕對路徑傳給 `verify`、`sync`、`watch` 和 MCP 的 `--background`。
2. 選好該聊天室並停留在最新訊息，保留 LINE 主視窗，用 ⌘Tab 切回其他程式，讓 LINE 留在背景。終端機需有輔助使用權限。
3. 在 `che-line-mcp/` 內依需要選擇指令。除了 `inspect`，其他指令會在本機讀取已選取聊天室的訊息欄位，僅輸出固定狀態與統計。請只在已授權的聊天室使用。

| 指令 | 行為 |
|---|---|
| `.build/release/line-background inspect` | 只看控制項類型、數量及可用欄位。加上 `--rows` 可比較訊息清單的列結構與各種唯讀取法，`invalid_element` 計算 LINE 已無法提供的控制項。此指令不讀取文字。 |
| `.build/release/line-background check` | 檢查訊息欄位是否提供文字，不寫檔、不輸出內文。 |
| `.build/release/line-background verify` | 核對原檔與畫面接續處，回報相符筆數與預計新增筆數，不寫檔。 |
| `.build/release/line-background verify --counts` | 在同一份穩定畫面上執行接續驗證與結構統計，不輸出訊息或寫檔。查看 `verification`，只有 `matched` 和 `current` 會附上 `verified_matches` 與 `pending`。 |
| `.build/release/line-background sync` | 核對後儲存一次，若內容未變不重寫。 |
| `.build/release/line-background watch` | 前一次檢查結束後等 15 秒再檢查。LINE 在前景或暫時找不到訊息區時暫停，恢復後重新核對身分與內容。畫面未變時不重做比對。按 Ctrl+C 停止，不安裝常駐服務。 |

`verify` 回報 `matched` 時，`matched` 數字表示接續區段內完全相符的筆數，`pending` 是預計新增筆數。`current` 表示目前可核對的範圍沒有新資料。有新增資料時會在記憶體裡先編碼再解碼，檢查大小、觀察時間與資料一致性。這不代表已取得寫入權限，實際落檔需另行執行 `sync` 或 `watch`。`updated` 表示已寫入，`added` 才是實際新增的筆數。背景工具不保證 LINE 本身已經同步，也不保證目前畫面包含所有新訊息。

### 避免混入其他聊天室

只取同一個聊天輸入區旁的訊息清單，最多讀取最後 256 個控制項。兩次讀取要一致，寫入前再核對一次。[接續比對](Sources/LineLocalReader/BackgroundUpdates.swift)要求既有紀錄尾端與可見清單開頭有唯一的一段重疊，至少三筆、兩種不同內容且其中一筆達 12 個 UTF-8 位元組。時間可辨識時也要一致。重複發言依原本順序保留。

[Mac 輔助使用文字](Sources/LineBackgroundKit/AXTranscript.swift)可能將時刻放在末尾。程式會換算上午、下午時刻，分開處理獨立日期和未讀分隔線，保留訊息內的逗號及換行。若有無法辨識的列，只有最後一個缺口之後的連續資料可以建立新的接續點。顯示文字與匯出格式有差異時，還要核對重疊段每一列的時分、原檔最後一筆及一段唯一的連續相符文字。這種情況下須有過半的列文字與時刻完全相符，涵蓋至少兩個不同時刻。原檔不會依畫面內容改寫。

實測時，LINE 曾回報部分輔助使用控制項失效。在相同聊天室重新載入較多訊息後，接續驗證才通過。若 `verify --counts` 回報 `history_gap`，請先查看 `blocked_by_missing_rows`。此欄位只在能唯一定位原檔末筆時提供。若為 `true`，代表末筆之後有未知列，或前面有缺口導致可用的連續舊紀錄不足。`contiguous_reference_rows` 是最後一個缺口後直到原檔末筆的可用列數。即使 `trailing_known` 顯示後面有帶時間的文字，也不能把它當成已驗證的新增筆數。可以自行在原聊天室往上捲動以載入先前訊息，再回到最新訊息，用 ⌘Tab 切回其他程式後重新驗證。程式不自動捲動或改讀別的聊天室。

這是內容比對，無法證明 LINE 帳號識別碼。切換聊天室前請先停止 `watch`。程式會固定本次的清單控制項與原始檔身分。若控制項被替換，或原始檔被改寫、換檔，程式會停止。重新選定來源後再啟動。

| 狀態 | 處理方式 |
|---|---|
| `select_one_export`、`export_missing` | 選定唯一的對照檔。 |
| `line_not_background`、`paused_frontmost` | LINE 在前景，暫不擷取。 |
| `paused_no_window` | 監看程式找不到訊息區。保留視窗，確認選取狀態，切到其他程式後再檢查。若原清單控制項被換掉，程式會以 `view_changed` 停止。 |
| `pane_missing`、`pane_ambiguous`、`panel_open` | 無法辨識單一聊天區，請先確認選取狀態。 |
| `text_unavailable`、`unsupported_row` | 訊息控制項無可用文字或格式不支援，無法宣稱已更新。 |
| `history_gap`、`insufficient_overlap`、`ambiguous_overlap` | 無法安全接續，停止寫入。確認聊天室是否正確，必要時重新匯出一份新檔。 |
| `source_changed`、`view_changed`、`invalid_journal` | 來源異動或更新檔不符，先保留原檔與更新檔，不自動重設。 |

### 查詢背景更新

原檔不修改。新增紀錄以使用者專屬權限保存在 `~/Library/Application Support/che-line-mcp/background/` 下。資料夾為 `0700`、更新檔為 `0600`。這些檔案包含私人文字。主機指定的來源位置與檔案版本必須相符。Mac 換時區後照樣可以接續（見[換時區](#換時區)）。請固定使用相同的指定方式，避免一次使用預設資料夾、另一次改成指定單檔。每份更新檔上限 32 MiB 或 10 萬筆，達上限後會拒絕新增。

把 MCP 的 `args` 設為 `["--background"]`，或在後面加上與背景工具相同的絕對路徑。伺服器只合併查詢原檔與本機更新檔，不觸發擷取。只查原檔可用 `--exports /指定檔案的絕對路徑.txt`。若更新時沒有完整日期，`sent_at` 會是 `null`，`observed_at` 代表本機取得資料的時間，`displayed_time` 保留可辨識的時分。這類資料依觀察時間排序及篩選，查詢會列出 `partial_reasons`。

## 從 MCP 下載聊天室

只在要下載時執行一次授權設定。請在執行 MCP 的程式環境下使用同一份執行檔。

```sh
.build/release/CheLineMCP --setup
.build/release/CheLineMCP --check-accessibility
```

使用下載的執行檔時，執行 `~/bin/CheLineMCP --setup` 和 `~/bin/CheLineMCP --check-accessibility`。執行檔更新之後，權限是否還在，用 `--check-accessibility` 確認。

`--setup` 主動要求權限，本機若仍未核准會顯示設定視窗。macOS 27.3 起只要求控制 LINE。若沒有系統提示，在「隱私權與安全性 → 覆蓋系統與 App 防護」按「＋」，從「最近要求」選執行工具的程式，按「選擇 App」並只選 LINE。參見 [Apple 的權限說明](https://support.apple.com/zh-tw/149699)。較舊的 macOS 請使用「輔助使用」。`--check-accessibility` 只檢查當下權限，`status` 為 `granted` 才表示核准。不同 MCP 主機的權限可能不同。

將上方設定的 `args` 改為 `["--exports"]`，或使用 [che-msg 外掛](../plugins/che-line-mcp/)。讓 LINE 保持開啟、留在背景，視窗不要隱藏或縮到 Dock。MCP 啟動、列舉工具及查詢均不會操作 LINE。只有主動呼叫 `download_chat_history` 才會擷取。

### 用部分名稱找聊天室

只記得名稱的一部分時，先呼叫 `search_chat_list` 查出完整名稱。要下載時，請先在 LINE 裡打開那個聊天室，再把回傳的 `title` 交給 `download_chat_history`。還沒下載過的聊天室也能找。它與 `search_chats` 不同：`search_chats` 只搜本機已保存的紀錄。

```json
{"query": "小晴"}
```

- 只讀 LINE 主視窗左側的聊天清單，不按、不切換、不捲動，不觸發已讀。LINE 在前景也可以用，但要開著主視窗並已選取一個聊天室。
- 比對名稱時忽略大小寫、全形半形和空白。不比對最後一則訊息，也不回傳它。
- `unique` 為 `false` 表示清單裡還有別的列可能是這個名稱，例如同名。在 LINE 裡打開時，請確認是要的那一個。最後訊息裡剛好有單獨的「3人」時（例如「小明, 晚餐, 3人, 7點, 昨天」），這一列會被當成群組「小明, 晚餐」，所以另一個「小明」仍標成 `true`。
- `unreadable_row_count` 裡的列有兩種，對 `unique` 的影響不同。完全沒有標題的列無法比對，不影響 `unique`，所以清單裡可能還有同名的聊天室而程式不知道。列和裡面的按鈕都有標題、但看不出是同一個名稱時，只要兩個標題都可能是這個名稱，這一列仍會算進去。
- 列標題有三段以上時，只列出第一個「, 」之前的部分，因為後面可能是訊息。`whole_name` 為 `false` 表示列出的名稱可能被截短了，不要拿它當 `chat_title`。這時請在 LINE 裡只打開那個聊天室，再不指定名稱下載。名稱本身像「研究, 5人, 二組」時分不出來，仍會標成 `true`。
- **`unreadable_row_count` 不是 0 時，找不到不代表沒有這個聊天室。** LINE 26.7 更新一列時會換掉裡面的按鈕，清單卻還列著舊的，也還列著已經移除的列；程式改向那一列詢問現在的按鈕，並略過已經移除的列（[#182](https://github.com/PsychQuant/che-msg/issues/182)）。但 LINE 有時沒有替某些列保留按鈕，這些列就讀不到：2026-12-27 晚上 265 列有 1 列，隔天早上 450 列有 173 列。仍有讀不到的列時，請在 LINE 裡只打開那個聊天室，再不指定名稱下載。

### 下載

| 傳入參數 | 執行範圍 |
|---|---|
| `{}` | 目前唯一開啟的聊天室。多個聊天室同時開啟時，請指定名稱。 |
| `{"chat_title":"讀書會"}` | 開著的聊天室裡，名稱完全相同的那一個。主視窗和獨立視窗都算。 |

**要下載的聊天室必須已經在 LINE 裡打開。** 請寫完整名稱，表情符號也算，群組不必寫人數。名稱本身就以「, 5人」結尾時，照樣寫完整名稱，程式會先找名稱完全相同的聊天室。

- 沒有開著時，不擷取，回報 `chat_window_not_found`。請在 LINE 裡打開它，回到原本的 App，再試一次。
- 有兩個以上開著的視窗符合時，回報 `chat_ambiguous`。例如「研究, 5人」可能是有 5 個人的「研究」，也可能是名稱就叫「研究, 5人」的群組，兩個都開著就分不出來。請只留要下載的那一個開著。
- 有開著的聊天室讀不到名稱、其他的又都不符時，回報 `chat_title_unavailable`。請只打開要下載的聊天室，再不指定名稱執行。

程式不會自行切換聊天室。在 LINE 26.7 按下清單中的一列，LINE 約 0.12 秒內就會跳到前景，那個聊天室也可能顯示已讀（[#170](https://github.com/PsychQuant/che-msg/issues/170)）。

擷取途中若你換了聊天室，或 LINE 跳到前景，程式會停止，不存訊息。存檔前會再核對一次；指定名稱時，若這時又開了另一個符合的視窗，也不存。沒有滑鼠、按鍵、剪貼簿、捲動、隱藏 LINE、開啟儲存視窗或自動重試。

- 只讀取訊息清單尾端最多 256 個已載入的控制項。必須取得穩定且可核對的連續尾段，至少三筆。無法辨識的列會切斷連續區段。資料不足或無法唯一核對既有對話時，回報 `insufficient_overlap`、`history_gap` 或 `ambiguous_overlap`。
- 第一次可建立獨立的片段，回報 `created`。確認與舊檔或先前片段有唯一重疊時，僅寫入新增訊息並回報 `updated`。沒有新資料時回報 `current`。若沒有能核對的具名舊檔且新片段自成一份，會明示 `no_verified_baseline`。
- 回覆包含 `message_count`、`matched_count`、`added_count`、`skipped_count`、`partial=true` 和 `complete_history=false`。不回傳內文、聊天室名稱或檔名。之後可用 `get_chats`、`get_chat_history` 或 `search_messages` 查詢。背景訊息的傳送日期未知，`sent_at` 為空值，`observed_at` 是本機觀察時間。
- 文字檔不變。新增片段儲存在 `~/Library/Application Support/che-line-mcp/exports/.loaded-history.json`。目錄權限 `0700`，檔案 `0600`。內容為本機私人資料，請勿上傳或提交至 Git。

#### 換時區

LINE 會用 Mac 現在的時區顯示時刻，換時區後同一則訊息的時刻也跟著變。程式記下每則新增訊息是在哪個時區讀到的，比對前先換算成現在的時區（[#227](https://github.com/PsychQuant/che-msg/issues/227)）。

- `displayed_time` 是當時畫面上的時刻，`displayed_timezone` 是當時的時區。回覆最外層的 `timezone` 是讀取器現在的時區，兩者可以不同。
- 匯出的文字檔沒有寫時區。`download_chat_history` 和 LINE 畫面核對成功過的檔案，固定用核對時的時區解釋，那次有沒有新訊息都算。`line-background` 的 `sync` 與 `watch` 也是這樣，但兩邊各記各的；只核對不寫入的 `verify` 不算。還沒核對過的檔案用 Mac 現在的時區解釋，換時區後 `sent_at` 會跟著偏移，也接不上 LINE 的畫面，這時下載可能另存成獨立的片段，舊訊息會重複。請先在新的時區重新匯出，並把舊檔移出這個資料夾，再下載；兩份都留著會回報 `ambiguous_overlap`。
- 換算用的是讀到訊息當時的時差。如果訊息傳送之後才切換日光節約時間，換算會差一小時，通常核對不上，不會寫入。例外是同樣的幾則訊息每小時整組重複一次，這時可能認錯組，漏掉中間的訊息。
- 換時區之前取得的 `next_cursor` 會回報 `source_changed`，請重新查詢。擷取途中換時區也一樣，這次不寫入。
- 存過兩個時區的訊息之後，0.13.0 以前的版本讀不了這份紀錄，會回報 `invalid_journal`。

**驗證範圍**　[#139](https://github.com/PsychQuant/che-msg/issues/139) 原先使用「儲存聊天」。在 LINE 26.7.0 實測時，即使先隱藏 LINE，完成存檔仍會搶焦點，因此 MCP 不採用這條路徑。新版的連續訊息比對用合成資料驗證過。[#170](https://github.com/PsychQuant/che-msg/issues/170) 依 LINE 26.7.0 實際的列標題與標頭改了名稱的讀法，只用合成的控制項驗證過。清單中讀不到標題的列仍然找不到。

## 不用程式控制滑鼠匯出

[命令列工具](Sources/LineCaptureKit/Capture.swift) 的 `save` 與 MCP 使用同一套背景流程。下方的 `--guided` 等互動指令保留給需要前景操作的舊版介面。

### 從聊天室開始

在 `che-line-mcp/` 執行以下指令。這個模式會先顯示本次的專用資料夾路徑，你可以在切回 LINE 前先複製。

```sh
.build/release/line-capture save --guided
```

1. 複製終端機顯示的整行路徑，開頭是 `~/Library/Application Support/che-line-mcp/exports/LINE-`。每次啟動的路徑都不同。
2. 在 5 分鐘內切回 LINE 的目標聊天室，展開「⋮」並等候儲存視窗。程式會核對「儲存聊天」的焦點。
3. 確認已在儲存視窗，才自行按 ⌘⇧G。只在「前往檔案夾」的路徑欄貼上並確認。若畫面是聊天室，請停下，不要貼上或按 Return。
4. 選好資料夾後，讓 LINE 保持在前景，由程式命名與儲存。資料夾選擇也有 5 分鐘限制。只有 `saved` 搭配訊息筆數才表示新檔已通過驗證。若 LINE 寫入較久，可依下方「接續驗證」操作，不用再次匯出。

### 接續驗證

工具按下儲存後最多等候 120 秒，檔案必須非空白，且至少連續兩秒未變動才會解析。收到 `save_unconfirmed` 時先不要再次匯出。如果輸出包含 `recovery_token`，可在 LINE 寫入完成後使用以下指令。把 `LINE-<UUID>` 整段替換成本次取得的代號。

```sh
.build/release/line-capture save --finish 'LINE-<UUID>'
```

這項操作不會啟動 LINE 或使用輔助使用權限。它只接受專用目錄下的一個隨機子資料夾代號，拒絕自訂路徑、連結、多份檔案和既有同名目的檔。核對唯一的新匯出檔並解析後，才將它移到 `exports`，保留原始檔案內容。成功後暫存路徑不再適用。

### 依目前畫面選擇指令

| 指令 | 程式會做的事 |
|---|---|
| `.build/release/line-capture inspect` | 只回報控制項狀態，不觸發操作，不讀聊天文字或視窗標題。 |
| `.build/release/line-capture inspect --wait-menu` | 等候 150 秒。切回 LINE 並自行展開「⋮」，檢查「儲存聊天」公開哪些動作。 |
| `.build/release/line-capture panel` | 嘗試觸發 LINE 的「儲存聊天」。出現可辨認的存檔視窗即停止，不填檔名或按儲存。只想觀察時請用 `inspect`。 |
| `.build/release/line-capture save --guided` | 從選好的聊天室開始，先提供本次路徑，由使用者選擇資料夾，程式核對並另存。 |
| `.build/release/line-capture test-panel` | 背景測試開啟和取消儲存視窗，不寫入聊天檔。加 `--check-name` 可測試填入隨機檔名後取消。僅在接續測試視窗時加 `--cancel-current-panel`。 |
| `.build/release/line-capture save` | 與 MCP 的 `{}` 相同。只擷取已載入的片段，沒開儲存視窗。 |
| `.build/release/line-capture save --finish 'LINE-<UUID>'` | 只核對本次逾時的暫存檔，不操作 LINE。 |
| `.build/release/line-capture save --current-panel` | 實驗功能。只接續眼前的 LINE 聊天儲存視窗。核對原視窗與檔名欄位的焦點後，才嘗試用 ⌘⇧G 切換到新建的私有資料夾。 |
| `.build/release/line-capture save --choose-folder` | 接續原本的 LINE 聊天儲存視窗。由使用者選擇本次的專用資料夾，核對完成後由程式命名及儲存。這個指令不送出任何按鍵。 |

使用 `panel` 或互動式儲存選項時，執行後切回 LINE，保持前景且不要切換聊天室。若「⋮」沒有明確的聊天選單標籤，請自行展開。程式只在能核對目標時才啟用控制項。在聊天選單中只會向 LINE 送下方向鍵或空白鍵。只有明確指定 `save --current-panel` 才會在儲存視窗送出 ⌘⇧G。每次都重新核對焦點。沒有滑鼠注入、座標點擊、剪貼簿、全域按鍵或自動按 Return。工具不會自行啟動、切換或關閉 LINE。

互動式儲存遇到位置不明時會停止。MCP 及未加選項的 `save` 不會自行改用互動模式。

若「前往檔案夾」無法自動辨識，可用下列方式選擇目的地。這項流程已通過模擬測試，實機結果見下方。

1. 確認 LINE 仍顯示該聊天室的儲存視窗。如果已收起，可重新執行 `line-capture panel` 並手動展開「⋮」。不要修改預填檔名。
2. 在終端機執行 `.build/release/line-capture save --choose-folder`，複製它提示的整行 `~/Library/Application Support/che-line-mcp/exports/LINE-…`。每次的資料夾都不同，最長等候 5 分鐘。
3. 用 ⌘Tab 回到 LINE，先確認眼前仍是原本的儲存視窗。自行按 ⌘⇧G，只有在看到「前往檔案夾」的路徑欄時才貼上並確認。若看到的是聊天室，請停下，不要貼上或按 Return。
4. 選好資料夾後讓程式接手，請勿再按儲存。只有同一個視窗、位置選單、檔名欄和儲存按鈕都符合，且本次建立的私有資料夾仍在原處，才會繼續。成功後可用 `CheLineMCP --exports` 查詢。

使用 `save --guided`、`save --current-panel` 或 `save --choose-folder` 時需保留 LINE 預填的檔名與該欄位焦點。工具會先核對儲存、取消和檔名控制項。當位置選單只提供名稱時，會比對這次新建、具隨機識別碼的子資料夾，再以檔案描述元核對資料夾身分。新檔驗證成功後才移至 `exports`，若目的地已存在便拒絕取代。結束時只嘗試移除本次新建的空資料夾。若 LINE 已寫入檔案但驗證失敗，會保留資料夾及檔案。

| 狀態 | 判讀 |
|---|---|
| `inspected` | 完成唯讀檢查。`targets` 是辨識出的「儲存聊天」數量，`press` 代表控制項有列出 AXPress。`focusable` 表示可以要求設定焦點，`focused_in_menu` 表示目前焦點在選單內。`target_focused` 才表示焦點在「儲存聊天」上。 |
| `accessibility_required`、`line_not_identified` | 檢查輔助使用權限，並確認只有一個標準安裝位置的 LINE 正在執行。 |
| `menu_timeout`、`manual_menu_required`、`manual_command_required` | 沒有偵測到目標或缺少可靠動作。可自行使用 LINE 的「儲存聊天」。 |
| `focus_changed`、`ambiguous_command`、`panel_unconfirmed` | 焦點或控制項不符，或無法確認存檔視窗。先確認 LINE 畫面再決定後續操作。 |
| `panel_ready` | 已辨識儲存視窗，未輸入檔名或按儲存。 |
| `manual_destination_required`、`destination_unconfirmed`、`replacement_refused` | 位置、檔名或覆蓋狀態無法安全確認，程式不會按取代。 |
| `unexpected_panel`、`panel_not_frontmost` | 找不到符合條件的 LINE 儲存視窗，或等候回到前景逾時。 |
| `folder_prompt_unconfirmed`、`folder_entry_unconfirmed`、`folder_change_unconfirmed` | 未確認「前往檔案夾」視窗、輸入欄位或目的地變更。程式停止，不按儲存。 |
| `save_unconfirmed` | 已嘗試儲存，未能驗證新檔。請先檢查結果，避免重複匯出。 |
| `saved` | 隨機命名的檔案已穩定、確認是本人擁有的單一一般檔案並設為 `0600`，解析完成，只列筆數與缺漏數。 |

**實機檢查（2026-12-16）**　LINE 26.6.0 在前景時，使用者自行展開「⋮」。`inspect --wait-menu` 在有焦點的選單中辨識出 12 個控制項，只有一個「儲存聊天」。它可用，且 `AXFocused` 可設定，但沒有列出 `AXPress`、`AXPick` 或 `AXConfirm`。當時鍵盤焦點在選單內。這次唯讀檢查未操作按鈕或讀取訊息，無法單憑焦點屬性證明能完成匯出。

**實機操作**　取得測試授權後，程式先對「儲存聊天」設定焦點，重新讀取後確認焦點確實在該項目，再只送一次空白鍵。使用者目視確認儲存視窗出現，程式也核對到唯一的檔名欄位、儲存與取消按鈕。選單項目額外列出的動作是 `AXRaise`，程式未呼叫它。此次開啟視窗沒有移動或點擊滑鼠。視窗載入時曾暫時無法取得前景狀態，現在會區分「沒有回應」與「確實退到背景」。在選單中失去焦點仍會停止，送出指令後只等候視窗，不重複按鍵。

**實機匯出與驗證**　使用者在 `save --guided` 流程自行選擇指定的隨機資料夾，工具重新核對位置、填入隨機檔名並觸發儲存。這次 LINE 從建立檔案到最後寫入約 17 秒，超過當時的 15 秒時限。更新讀取器後以 `save --finish` 驗證同一份無標頭文字檔，取得 `saved`，原檔移入正式目錄後的檔案編號、大小及修改時間一致，檔案權限為 `0600`。已用正式目錄完成 MCP 讀取、分頁、搜尋及缺漏標示檢查。延長時限後的單次自動驗證另以測試涵蓋，未為測試再次匯出私人對話。

**全自動選擇資料夾的限制**　儲存視窗可辨識 1 個檔名欄位、1 個位置選單，但位置選單只提供名稱，未提供完整目錄。接續操作時，程式核對到原本的 LINE 儲存視窗和檔名焦點後送出一次 ⌘⇧G。未能在原視窗下確認「前往檔案夾」的輸入欄位，因而回報 `folder_prompt_unconfirmed`，未填路徑或按儲存。

LINE 在背景時，macOS 選單列有 6 個頂層項目。檢查器只核對其中 2 個符合指定類別的選單，14 個指令均未符合「儲存聊天」。這無法排除其他選單或前景狀態下有快捷鍵。

## 原生 Path 0

預設模式只有 `get_local_status`。明確指定 `--native` 時，程式會先用原生讀取器驗證指定的測試範圍。通過後，這次連線才會加入 `get_chats`、`get_chat`、`search_chats`、`get_chat_history`、`search_messages` 五個唯讀工具。查詢範圍限驗證過的帳號和聊天室，不開放其他帳號、輸出檔案、傳送或修改。

### 怎麼檢查這台 Mac

在專案根目錄執行以下指令。使用 macOS 與 Swift 6，首次建置若沒有本機快取，SwiftPM 需取得 [Package.resolved](Package.resolved) 鎖定的相依套件。建置後的程式不需要網路。

```sh
cd che-line-mcp
swift build -c release --disable-automatic-resolution
.build/release/CheLineMCP --check
.build/release/CheLineMCP --verify-native
```

| 指令 | 讀取內容與結果 |
|---|---|
| `--check` | 只檢查候選檔頭。結束碼 0 代表診斷已執行，`reader_status: not_configured` 表示這個模式沒有啟用訊息查詢。 |
| `--verify-native` | 直接檢查原生來源，無須先有 MCP 聊天工具。沒有指定測試範圍時，最多檢查資料表結構。驗證成功回傳 0，受阻回傳 3 和 `blocked_at`，不印出識別碼或訊息。 |
| `--native` | 啟動前重新驗證，成功才開放指定範圍的查詢。驗證不通過時仍能用 `get_local_status` 查原因。 |
| 不加參數 | 啟動只提供診斷的 stdio MCP。啟動和列出工具不讀原生資料。 |

`--version` 顯示版本，`--help` 顯示用法。

### 這次實機結果

2026-12-16 在 macOS 27.3、LINE 26.6.0（4004）、Apple Silicon、Swift 6.4.4 上，確認 LINE 已關閉後，以 `0.3.1-dev` 重跑 `--verify-native`。這次沒有指定測試帳號，SQLite 在嘗試辨識主檔結構時回報錯誤。

**關閉 LINE 的條件已滿足。** [獨立命令列](Sources/CheLineMCPCore/Server.swift#L15)使用一般檔案讀取器，沒有傳入已解鎖的 SQLite 交易。舊版在檔頭不符時直接停止。0.3.1-dev 的[唯讀驗證](Sources/LineLocalReader/ReadOnlyStore.swift#L51)會讓系統 SQLite 實際讀取結構目錄，確認能辨識主檔後才查詢應用程式資料表。這次 SQLite 回報 `SQLITE_NOTADB`（26），沒有進行解密、測試金鑰或查詢對話。

```json
{
  "access_path": "path0",
  "source": "local-cache",
  "line_state": "closed",
  "reader_status": "blocked",
  "blocked_at": "file_format",
  "reason": "sqlite_notadb",
  "can_read_messages": false,
  "sync_state": "unknown"
}
```

同一台 Mac 的 `--check` 檔頭統計如下。只有執行檔頭掃描的診斷才會列出數量。

```json
{
  "access_path": "path0",
  "source": "local-cache",
  "line_state": "closed",
  "reader_status": "not_configured",
  "primary_count": 1,
  "auxiliary_count": 5,
  "sqlite_headers": 1,
  "unknown_headers": 5,
  "short_headers": 0,
  "unsafe_files": 0,
  "unreadable_files": 0,
  "can_read_messages": false,
  "reason": "unrecognized_header",
  "sync_state": "unknown"
}
```

`primary_count` 和 `auxiliary_count` 是依檔名形態辨認的候選檔案數，不能推算帳號或聊天室數。`sqlite_headers` 合計所有候選來源，即使輔助檔有 SQLite 檔頭，也無法證明主資料庫可讀。`unreadable_files` 計算檔頭讀取失敗的數量，與能否解讀聊天內容分開。

這次另以 SQLite 3.49.1 唯讀檢查資料表結構，不查訊息資料列。主檔、3 個附屬 `.edb` 和 `AutoSuggest` 的 1 個 `.edb` 全部回傳 `SQLITE_NOTADB`。唯一可辨認的 SQLite 檔沒有副檔名，其 4 張表是 `_meta_info`、`_sticker_metadata`、`_sticonMetadata` 和 `_combination_sticker_metadata`。這次沒有在其中找到可供查詢的聊天室或訊息表。這些結果不足以判斷其他版本或加密方式。

另外檢查了 LINE 和分享延伸功能宣告的共用容器。其 `Real/Library/Data/Caches` 包含分層媒體快取，`e` 目錄下沒有副檔名的候選檔案可見圖片、壓縮檔、短檔及無法辨識的檔頭，未發現一般 SQLite 檔頭。未能把快取檔核實為指定帳號、聊天室和訊息的完整附件。因此診斷工具不掃描該共用容器，亦不開放附件另存。

### 是否需要解密

**這版 LINE 有使用 SQLite 加密元件的明確證據，但還沒解開任何聊天資料庫。** 2026-12-15 核對 LINE 26.6.0（4004）安裝套件的公開聲明，結果如下。

| 證據 | 可以確認的範圍 |
|---|---|
| `/Applications/LINE.app/Contents/Resources/opensource_notice.txt` 第 10–12 行及第 805–823 行 | LINE 將 [SQLite3-Encryption](https://github.com/darkman66/SQLite3-Encryption) 列為使用中的元件，並將加密部分歸於 wxSQLite。該檔的 SHA-256 與同一套件內 `_CodeSignature/CodeResources` 所列摘要相符。 |
| [wxSQLite3 相容格式說明](https://utelle.github.io/SQLite3MultipleCiphers/docs/ciphers/cipher_overview/) | 有多種格式。套件聲明沒有說明每個 `.edb` 使用哪一種、相容版本或是否另有封裝。 |
| [SQLite 的 `SQLITE_NOTADB` 說明](https://sqlite.org/rescode.html#notadb) | 一般 SQLite 無法辨認檔案，單憑錯誤碼無法區分加密、其他格式或損毀。 |

若原生檔確實採用這類加密，直接讀取需要**相容的資料庫格式與該資料庫的有效金鑰**，或由 LINE 提供能代為解密的授權介面。公開的加密元件本身不含使用者的資料庫金鑰。這次未找到 LINE 對個人帳號開放的 Mac `.edb` 解密或唯讀介面，因此只分別記錄檔頭掃描和 SQLite 的辨識結果，不因套件聲明就判定為特定格式。未擷取金鑰、嘗試密碼或讀取私人訊息。

[Letter Sealing](https://help.line.me/line?contentId=50000087&lang=zh-Hant) 保護通訊雙方的訊息。[LINE 加密白皮書](https://www.lycorp.co.jp/en/privacy-security/line-encryption-whitepaper-ver2.2.pdf)沒有提供 Mac 本機 `.edb` 的解密介面。[備份啟用碼](https://help.line.me/line/smartphone?contentId=20020033&lang=zh-Hant)用於移動帳號時復原聊天記錄。這個 MCP 不要求輸入手機認證碼、備份啟用碼、密碼或金鑰。

若 LINE 本身能顯示訊息，可使用官方的[儲存聊天](https://help.line.me/line/smartphone/pc?contentId=20007388&lang=zh-Hant)功能取得指定聊天室的文字。電腦版只會儲存當下可顯示的內容，[手機和電腦可見的歷史也可能不同](https://help.line.me/line/desktop/pc?contentId=20023289&lang=zh-Hant)。這是另一種取得資料的方式，Path 0 不會自動操作 LINE 或讀取匯出檔。

### 合成資料的加密相容性實驗

在同一台 Mac 上，使用 [SQLite3 Multiple Ciphers 2.8.0](https://github.com/utelle/SQLite3MultipleCiphers/releases/tag/v2.8.0)（SQLite 3.54.1）建立一個明文對照組和兩個採用 [wxSQLite3 相容格式](https://utelle.github.io/SQLite3MultipleCiphers/docs/ciphers/cipher_overview/)的測試資料庫。每組都有 3 筆合成訊息，包含兩筆同秒、同內容但 ID 不同的中文訊息，以及一筆較早的唯一驗收標記。加密組的金鑰由測試當場建立，與任何 LINE 帳號無關。

| 測試組 | macOS 內建 SQLite 3.54.0 | 相容元件未提供金鑰 | 相容元件使用無關金鑰 | 相容元件使用原金鑰，關閉再重開 |
|---|---|---|---|---|
| 明文 | 3 筆 | 歷史 3 筆、搜尋命中 2 筆 | 不適用 | 不適用 |
| wxSQLite3 AES-128-CBC | 無法辨認 | 錯誤 26 | 錯誤 26 | 兩次均為歷史 3 筆、搜尋命中 2 筆 |
| wxSQLite3 AES-256-CBC | 無法辨認 | 錯誤 26 | 錯誤 26 | 兩次均為歷史 3 筆、搜尋命中 2 筆 |

驗證時，測試程式在記憶體內持有臨時金鑰，將已開啟的唯讀交易交給 [ReadOnlyStore](Sources/LineLocalReader/ReadOnlyStore.swift)。Swift 直接辨識資料表、讀出資料列，再由[查詢程式](Sources/LineLocalReader/Query.swift)核對聊天室、歷史順序、搜尋命中和查無結果。唯讀連線拒絕寫入，檔案 SHA-256 前後相同。兩個加密組在不同條件下都出現錯誤 26（`SQLITE_NOTADB`），因此**無法用這個錯誤碼判斷 LINE 的實際加密格式或金鑰**。這個實驗沒有使用 LINE 檔案，原生驗收仍未通過。

### 原生讀取器的支援條件

1. [LINE 程序檢查](Sources/LineLocalReader/LineAppState.swift)以精確名稱確認 LINE 是否已關閉。讀取前後都要確認，執行中、無法辨認或狀態改變時都不回傳內容。前後檢查無法保證偵測到兩次檢查之間極短暫的啟停。
2. [NativeReader](Sources/LineLocalReader/NativeReader.swift) 從固定的 LINE 資料夾選取唯一符合條件的主檔，拒絕連結、特殊檔案、非本人擁有的檔案及尚有內容的交易日誌。以系統 SQLite 的唯讀、不可變連線開啟一般 SQLite 檔案。檔案身分、大小或變更時間改變時，舊驗證失效。
3. [ReadOnlyStore](Sources/LineLocalReader/ReadOnlyStore.swift) 只接受可唯一辨認的普通資料表。聊天室和訊息都要有帳號及聊天室欄位，另須有標題、訊息 ID、明確標示秒或毫秒的 Unix 時間、內文。缺少或無法確定的欄位會中止驗證，沒有內文的資料列會標明缺漏。帳號與聊天室條件以綁定參數傳入。單次快照最多 100,000 筆、64 MiB 的訊息欄位資料，超過會明確失敗。
4. [授權交易介面](Sources/LineLocalReader/NativeReader.swift)允許 Swift 主程式借出已授權的 SQLite 唯讀交易。來源身分、交易狀態、資料表或測試範圍檢查失敗時停止，不改開其他檔案。**這台 Mac 尚無可用的 LINE 解密連線。** 實機指令不會載入測試用加密元件。

支援的欄位組合是讀取器的檢查規則，只有[合成磁碟測試](Tests/LineLocalReaderTests/NativeReaderTests.swift)證據。LINE 26.6.0 的原始資料表結構仍未知，不能從副檔名或元件名稱推定。

### 在 Swift 主程式內使用已授權的唯讀交易

當同一個 Swift 程序已持有正確主檔的授權唯讀交易時，可連結 `LineLocalReader` 和 `CheLineMCPCore` 兩個 SwiftPM 函式庫。由主程式實作 `AuthorizedSQLiteSession`，在交易有效期間同步呼叫一次回呼。讀取器不保留指標，不負責取得密碼、解鎖、結束交易或關閉連線。此介面不能跨程序借用正在執行的 LINE 連線。

```swift
import CheLineMCPCore
import LineLocalReader

func serveVerifiedChat(session: any AuthorizedSQLiteSession, accountID: String, chatID: String) async throws {
    let check = try LineServer.verifyNative(session: session, accountID: accountID, chatID: chatID)
    guard check.ready else { return }
    try await LineServer.run(session: session, accountID: accountID, chatID: chatID)
}
```

主程式須使用相同的 SQLite 引擎，交易中的 `main` 必須是固定 LINE 目錄內唯一的主檔，並開啟 `query_only`、關閉 `trusted_schema`。讀取器會核對[連線的主檔名稱](https://www.sqlite.org/c3ref/db_filename.html)、[唯讀狀態](https://sqlite.org/c3ref/db_readonly.html)和檔案是否被替換。驗證與啟動各自重做身分檢查。原生模式的命令列與 MCP 不接受交易指標、路徑、外掛或金鑰參數，預設診斷模式不受影響。

### 如何判斷下一步

| `reason` | 意義與處理 |
|---|---|
| `line_running`、`line_state_unknown`、`line_state_changed` | LINE 執行中、無法確認已關閉、讀取前後狀態不一致。程式不會自行關閉 LINE 或交付查詢結果。 |
| `multiple_stores` | 無法唯一選定主檔，不自行挑選帳號。 |
| `unsupported_schema`、`invalid_record` | 資料表或欄位對應無法確認，或資料型別不符。 |
| `unsafe_session` | 無法核實主程式提供的交易、引擎或主檔身分，已停止借用。 |
| `test_scope_required`、`chat_not_found` | 缺少測試範圍，或指定的帳號與聊天室沒有對應。 |
| `test_marker_missing`、`test_marker_ambiguous`、`incomplete_test` | 測試訊息缺少、重複，或測試對話不完整。 |
| `source_changed`、`snapshot_too_large` | 原生資料已變更，或超過快照上限，不回傳舊內容。 |
| `store_missing` | 沒有找到符合規則的主檔。確認 Mac 上是否曾使用 LINE，以及版本是否改變儲存位置。 |
| `permission_denied` | 系統拒絕讀取。檢查啟動此工具的程式是否有對應資料夾的讀取權限。 |
| `unsafe_source` | 路徑含連結、非一般檔案或其他不符合安全條件的來源。程式不會繼續讀取該檔案。 |
| `short_header` | 檔案不足 16 位元組，不能辨認格式。 |
| `unrecognized_header` | `--check` 只看檔頭，未找到一般 SQLite 標記。 |
| `sqlite_notadb` | `--verify-native` 或 `--native` 收到 SQLite 的錯誤 26，無法辨識資料庫。單憑此碼無法判斷加密方式。 |
| `sqlite_corrupt` | SQLite 回報結構異常，讀取器會停止，不修復或改寫來源。 |
| `unsupported_version` | 看得到 SQLite 檔頭，仍須驗證 LINE 的資料結構與訊息讀取方式。 |
| `mixed_sources` | 多個候選主檔的狀態不同。程式不猜測要用哪個帳號。 |
| `store_busy`、`read_failed` | 來源忙碌或其他讀取失敗，稍後可重做唯讀檢查。 |

## 將原生診斷接到 MCP 用戶端

將建置完成的執行檔絕對路徑填入 `command`。下列預設設定只提供診斷，呼叫 `get_local_status` 時傳入空物件 `{}`。已授權的隔離測試環境才使用 `"args": ["--native"]`，啟動前會執行下方的原生訊息驗證。

```json
{
  "mcpServers": {
    "che-line-mcp": {
      "command": "/absolute/path/to/che-msg/che-line-mcp/.build/release/CheLineMCP",
      "args": []
    }
  }
}
```

停用時從用戶端移除這個項目並結束該伺服器。程式不安裝背景服務、不建立自己的帳號資料庫，也不修改 LINE 的設定。

## Path 0 的存取範圍

- [原生檢查](Sources/LineLocalReader/NativeProbe.swift)只讀取目前使用者的 `~/Library/Containers/jp.naver.line.mac/Data/Library/Containers/jp.naver.line/Data/db/` 和其中的 `AutoSuggest/`，每個候選檔案最多讀取 16 位元組。只回傳統計與原因，省略檔名、路徑、識別碼及原始位元組。
- 不讀取鑰匙圈、登入資訊、系統日誌或通知。拒絕未宣告的參數，不接受自訂路徑或 SQL。不啟動或操作 LINE，不觸發同步、已讀或下載，不切換到匯出檔、官方帳號或網路 API。
- [查詢](Sources/LineLocalReader/Query.swift)與[輸出](Sources/LineLocalReader/LocalOutput.swift)已用合成快照測試。正式執行檔沒有提供合成資料開關。僅在原生讀取器能核實帳號與訊息關係後，才可註冊對應工具。詳見[共用規格](../docs/msg-mcp-protocal.md)。

## 測試

```sh
swift test --disable-automatic-resolution
python3 -B Tools/check_stdio.py .build/release/CheLineMCP
python3 -B ../tests/che-line-mcp/test_plugin.py
python3 -B Tests/ExportAcceptance/test_permission.py .build/release/CheLineMCP .build/release/line-capture .build/release/line-background
python3 -B Tests/ExportAcceptance/test_export.py .build/release/CheLineMCP
python3 -B Tests/ExportAcceptance/test_capture.py .build/release/line-capture
python3 -B Tests/ExportAcceptance/test_background.py .build/release/line-background .build/release/CheLineMCP
python3 -B Tests/NativeAcceptance/test_pages.py
```

以上測試不讀取真實 LINE 資料。若要核對本機檔頭統計與兩種介面的結果，在 `Tools/check_stdio.py` 的指令末尾加上 `--check-local`。測試包含初始化、列出工具、拒絕不支援的操作、參數檢查與關閉連線。終端機測試不會自行下載或發行執行檔。

若要重跑[加密相容性實驗](Tests/EncryptionInterop/verify.py)，在 `che-line-mcp/` 下先將[官方原始碼壓縮檔](https://github.com/utelle/SQLite3MultipleCiphers/releases/download/v2.8.0/sqlite3mc-2.8.0-sqlite-3.54.1-amalgamation.zip)放在 `.build/interop/sqlite3mc-2.8.0.zip`。本次測試已下載，清除 `.build` 後才需要重新準備。測試使用 Python 3、Xcode 命令列工具與 macOS 內建 SQLite。

```sh
python3 -B Tests/EncryptionInterop/verify.py
```

測試在編譯前核對 SHA-256，預期值為 `426d5f6c1800f6da21bb2f6b8c1ec8f7cd219b48bc4d54319859e5c345444c0f`。它在私人暫存目錄內單獨編譯，不連網、不接受外部檔案或金鑰參數、結束後清除測試資料庫。這個元件沒有加入正式 MCP 的相依套件。

### 原生訊息驗收

獨立的[原生驗收](Tests/NativeAcceptance/test_native.py)先執行 `--verify-native`，通過後再以 `--native` 啟動 MCP 並交叉核對。未通過時輸出 `BLOCKED`，結束碼為 3，不開放對話查詢。

```sh
python3 -B Tests/NativeAcceptance/test_native.py .build/release/CheLineMCP
```

只在已授權且僅含合成訊息的隔離測試環境，於本機設定 `CHE_LINE_TEST_ACCOUNT_ID` 和 `CHE_LINE_TEST_CHAT_ID`。這兩個變數只用於選定既有測試範圍，不具備解密能力。測試對話須只有一則內文為 `LINE-LOCAL-EXAMPLE-42`。[驗證程式](Sources/LineLocalReader/NativeVerification.swift)逐頁核對兩次歷史查詢及一次搜尋，不限制標記須在第一頁。資料缺漏、重複標記、游標停滯或來源改變，都會停止驗收。一次驗證只對同一個程序、帳號、聊天室及檔案版本有效。驗證報告不印出訊息或識別碼。
