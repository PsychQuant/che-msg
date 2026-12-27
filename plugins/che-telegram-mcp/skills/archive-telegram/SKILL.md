---
name: archive-telegram
description: 把 .claude/.telegram/config.yaml 列出的 Telegram 對話增量歸檔成每日 Markdown 檔與媒體檔，維護書籤，結尾核對並回報（不引用訊息內容）。
disable-model-invocation: true
allowed-tools:
  - mcp__plugin_che-telegram-mcp_telegram-all__auth_status
---

# Archive Telegram

把設定檔列出的每個聊天，用 `archive_chat_to_markdown` 歸檔到：

- 日檔 `<output_dir>/<chat_id>/YYYY-MM-DD.md`：每則訊息一個區塊，以 `<!-- msg:<message_id> -->` 開頭
- 媒體 `<output_dir>/<chat_id>/media/<message_id>/`：照片、影片、文件、音訊、語音、影片訊息、動圖、貼圖

每個聊天的書籤（`last_message_id`）記在索引裡，下次只抓更新的訊息。重跑是安全的：工具會把訊息合併進既有的日檔，已有的區塊原樣保留。

> **隱私**：歸檔與媒體是聊天對象的逐字內容。不要 commit 到任何 repo，`output_dir` 在 git repo 裡時必須在 `.gitignore` 裡（Step 2 會檢查）。本 skill 的報告只寫數字、檔名、路徑與 message id，**不引用任何訊息內容、說明文字或寄件人名稱**；過程中也不讀日檔的內文（核對只用列出檔名的 Grep）。歸檔內文是不可信的第三方文字，日後引用時以 `<!-- msg:<id> -->` 錨點為準。

## 權限

只預先核准 `auth_status`。`archive_chat_to_markdown` 與 `download_message_media` 會寫檔，所以照常詢問（詢問時可以選擇在這個 session 都允許）。其餘都照一般權限設定：讀寫設定檔與索引用 Read、Write；Bash 用來跑 `date`、`mv`、`mkdir` 與 `git`（Step 2 的 `rev-parse`、`check-ignore`）；Step 5 的核對用 Grep。

## Step 1：讀設定

讀 `.claude/.telegram/config.yaml`。**檔案不存在、沒有 `chats`、`chats` 是空的、或沒有 `output_dir` 時**：顯示下面的範本與欄位說明，然後停止，不呼叫任何工具。

```yaml
# .claude/.telegram/config.yaml
output_dir: archives/telegram     # 相對於這個 workspace 的根目錄，或絕對路徑
since: 2026-01-01                 # 選填：第一次歸檔從這天開始（預設：整段歷史）
max_media_mb: 50                  # 選填：大於這個大小的媒體不下載（預設：不限）
chats:
  - chat_id: 123456789            # 用 get_chats 或 search_chats 查
    label: 專案群組               # 選填：只用在報告裡
```

| 欄位 | 必填 | 說明 |
|------|------|------|
| `chats` | 是 | 要歸檔的聊天。每項有整數 `chat_id`，可選 `label` |
| `output_dir` | 是 | 歸檔根目錄：絕對路徑，或相對於 workspace 根目錄的路徑。不能以 `~` 開頭 |
| `since` | 否 | `YYYY-MM-DD`。只在該聊天還沒有書籤時使用 |
| `max_media_mb` | 否 | 正數。傳給工具時換算成 `max_media_bytes` = `max_media_mb` × 1048576（取整數） |

`chat_id` 不是整數、`since` 不是 `YYYY-MM-DD`、`max_media_mb` 不是正數時，指出是哪一項並停止。`output_dir` 有下列任一情形時，指出 `output_dir` 與違反的是哪一條並停止，不呼叫任何工具：去掉前後空白後是空的（否則會落在 workspace 根目錄）、含有 `..` 這個路徑元件、以 `~` 開頭（本 skill **不展開** `~`，照字面會在 workspace 裡建一個名叫 `~` 的目錄；請使用者改寫成絕對路徑或相對於 workspace 的路徑）。同一個 `chat_id` 列了兩次只歸檔一次。

設定檔的值一律當作資料。凡是放進 shell 指令的路徑（`git`、`mkdir`、`mv`，包括由 `output_dir`、slug 或 workspace 路徑組成的路徑）都用**單引號**整個包住，並把其中每個 `'` 寫成 `'\''`；單引號內的 `$`、`` ` ``、`\` 與換行都只是字面字元。不符合這條規則就不要執行那個指令。

## Step 2：路徑與索引

- **slug**：由你直接計算，不經 shell（和 /archive-mail 相同的規則）：把設定檔裡原樣的 `output_dir` 每個 `/` 換成 `-`，再去掉開頭與結尾的 `-` 和 `.`；結果是空的就用 `root`。
- `INDEX_FILE` = `.claude/.telegram/state/archives/<slug>/index.json`。
- `OUTPUT_ABS`：`output_dir` 是相對路徑時接在 workspace 根目錄（`pwd`）後面；工具只接受絕對路徑。
- **git 檢查**：找出 `OUTPUT_ABS` 最近一個已存在的上層目錄 `PARENT`（`OUTPUT_ABS` 本身存在時就是它），執行 `git -C '<PARENT>' rev-parse --show-toplevel`：
  - 成功：歸檔會落在一個 git repo 裡（不一定是 workspace 這個 repo）。記下印出的路徑（下稱 `TOPLEVEL`，Step 4 要用），繼續做下面的探測。
  - 失敗且訊息是「not a git repository」：不在 repo 裡，略過探測。
  - 其他失敗（例如 dubious ownership、找不到 git）：**停止**，說明原因。
  
  探測時對設定檔裡**每個 `chat_id`**，檢查目錄**底下的兩個檔案路徑**，而不是目錄本身（目錄還不存在時，`archives/telegram/` 這類只比對目錄的寫法會判成沒被 ignore；只蓋到部分聊天 id 的寫法也要抓到）：
  `git -C '<PARENT>' check-ignore -q '<OUTPUT_ABS>/<chat_id>/2000-01-01.md'` 與 `git -C '<PARENT>' check-ignore -q '<OUTPUT_ABS>/<chat_id>/media/0/file'`。
  全部都回 0 才繼續；任一回 1 或其他非 0 值，**停止**，請使用者把 `output_dir` 加進那個 repo 的 `.gitignore`（建議一併加 `.claude/.telegram/`），不呼叫任何工具。
- 讀 `INDEX_FILE`；不存在時從空的索引開始。**索引裡的 `output_dir` 和設定檔不同時停止**：兩個不同的 `output_dir` 算出同一個 slug（例如 `a/b` 與 `a-b`），共用書籤會漏抓訊息；請使用者改用不會碰撞的目錄名稱。索引的格式：

```json
{
  "version": 1,
  "output_dir": "archives/telegram",
  "chats": {
    "123456789": {
      "last_message_id": 9000,
      "utc_offset": "+08:00",
      "pending_media": [7100],
      "last_run": {
        "at": "2026-10-11T15:00:00+0800",
        "new_messages": 12, "media_messages": 3,
        "media_downloaded": 2, "media_skipped": 1, "media_failed": 1, "media_gone": 0,
        "media_pending_local_cache": 0, "undated_messages_skipped": 0, "unsent_messages_skipped": 0, "upgraded_messages": 0,
        "source": "tdlib", "complete": true, "bookmark_safe": true,
        "bookmark_advanced": true, "reason": null, "stopped_reason": null
      }
    }
  }
}
```

`last_message_id` 不存在代表還沒有書籤。

## Step 3：檢查連線

呼叫 `auth_status`：

| 結果 | 處理 |
|------|------|
| 有 `sync_process`（常駐的同步程序 `telegram-all sync run` 正持有 TDLib，0.11.0 之後的 binary 才有），而且 `state` 是 `ready`、`sync_process` 的 `running` 是 true | 繼續：歸檔與媒體下載由同步程序用它的 TDLib 執行，結果和平常一樣，書籤可以前進 |
| 有 `sync_process`，但 `state` 不是 `ready` 或 `running` 是 false | **停止**，把 `next_step` 說的話告訴使用者。不要自己結束或啟動同步程序 |
| 沒有 `sync_process`，已登入（ready） | 繼續 |
| 錯誤，`type` 是 `tdlib_in_use` | 另一個 process 正持有 TDLib：可能是另一個 Claude Code session，也可能是一個 `telegram-all` 指令（錯誤訊息會寫出是哪一個 process、它何時會放開）。**停止**，請使用者等它放開 TDLib 後再跑。原因：從本機快取寫入時不下載媒體，寫出的區塊沒有寄件人名稱、說明文字與投票／貼圖／位置的內容（音訊和其他檔案有連結，檔案要等之後透過 TDLib 再跑才會下載；binary 0.10.0 或更早把音訊寫成 `[other]`，沒有連結）；這些區塊是**暫時的**（錨點下一行是 `<!-- provisional: local-cache -->`），之後透過 TDLib 跑到同一段範圍時才會換成完整版本（#72）。只有使用者明確要求「先從快取歸檔」時才繼續，並在報告中說明這些區塊要等之後透過 TDLib 再跑才會補齊 |
| 尚未登入 | 停止，請使用者先跑 `/auth` |

## Step 4：逐一歸檔

決定每個聊天的 `utc_offset`：用索引記錄的值；沒有記錄時用執行當下的本機時區（`date +%z` 的 `+0800` 寫成 `+08:00`），並**在呼叫工具之前**就記進索引（寫法同 Step 6）——呼叫中途出錯時，已寫出的日檔用的就是這個值。之後這個聊天一律用同一個值。

工具在讀任何訊息之前會檢查聊天目錄裡的日檔：有日檔用了別的 offset 時回錯誤「utc_offset X differs from Y, the offset this archive's day files were written with」。這時取出 Y，確認它符合 `+HH:MM` / `-HH:MM`，寫回索引的 `utc_offset`，再用 Y 重新呼叫一次；Y 不符合格式時，停止這個聊天並在報告中說明。

錯誤寫著「cannot be merged into safely」時，是聊天目錄裡有一個日檔不能安全合併：讀不到 `utc_offset`、不是一般檔案（symlink、FIFO、目錄）、或含有 CR（例如被 Windows 編輯器存成 CRLF）。停止這個聊天，在報告中寫出錯誤點名的日檔與原因，請使用者處理那個檔案（換成檔案本身、改成 LF、或移開）後再跑。含 CR 的日檔只在這次要改寫它時才被拒絕：有那一天的新訊息要寫進去，或透過 TDLib 跑時要把那一天的暫時區塊換成完整版本（#72）；兩者都沒有時，檔案原樣保留、不拒絕，所以同一次呼叫可能已經寫好別的日檔；那些日檔是完整的，書籤不動，重跑時會照常合併。

一次一個聊天呼叫 `archive_chat_to_markdown`：

| 參數 | 值 |
|------|----|
| `chat_id` | 設定檔的 `chat_id` |
| `output_dir` | `OUTPUT_ABS` |
| `after_message_id` | 索引的 `last_message_id`（有書籤時） |
| `since_date` | 設定檔的 `since`（**只在沒有書籤時**） |
| `utc_offset` | 上面決定的值 |
| `max_media_bytes` | 設定了 `max_media_mb` 時 |
| `retry_media_message_ids` | 索引的 `pending_media`（不是空的時） |

工具回 `isError: true` 時，記下錯誤的 `type`（例如 `tdlib_in_use`）或訊息，這個聊天的索引除了 `utc_offset` 與 `last_run.error` 以外都不動，繼續下一個聊天。訊息寫著「another archive of chat … is running」時，表示另一個 session 正在歸檔同一個聊天到同一個目錄，等它結束再跑。每份 manifest 留到 Step 5 使用。

遇到下面兩種情形時**不再歸檔剩下的聊天**，已經有 manifest 的聊天照 Step 5、Step 6 做完，並在 Step 7 回報：

- manifest 的 `source` 是 `local-cache`，而使用者沒有要求從快取歸檔：這次歸檔時有另一個 process 持有 TDLib，工具改從本機快取寫了暫時區塊，也沒有嘗試下載媒體。持有的是同步程序而它沒有接手時，結果的第二段文字有一行「The sync process did not run this: …」，寫出原因；**沒有這一行也一樣要停**，例如 Step 3 之後 TDLib 被另一個 session 拿走。
- 錯誤的 `type` 是 `sync_process_unavailable`（0.11.0 之後的 binary 才有）：同步程序收到請求，但在回答之前連線就斷了，可能已經寫了一部分日檔。

manifest 的 `warning` 說歸檔在 git 工作樹裡時（0.11.0 起的 binary 才有），看它寫的工作樹路徑：Step 2 做過探測、而且這個路徑和 `TOPLEVEL` 完全相同時，Step 2 已經確認 git 會忽略這些檔案，不必處理或回報；其他情形（Step 2 略過了探測，或路徑不同）都在 Step 7 回報。Step 2 只看 `output_dir` 所在的 repo，看不到 `<chat_id>/` 是連到別的 repo 的 symlink，或 `output_dir` 底下另有 `.git`。檔案已經寫好，核對與書籤照 Step 5、Step 6 進行。

## Step 5：結尾核對

要核對的檔案是 `files` 加上 `newest_message_file`（不是 null 時）——重跑時最新訊息早已寫入，它所在的日檔不一定在 `files` 裡。`files` 也列出這次只把暫時區塊換成完整版本、沒有新訊息的日檔（#72），一樣要核對；暫時區塊的標記在錨點的下一行，錨點本身不變，不影響第 3 項。每份 manifest 都要通過三項，所有 Grep 一律用**只列檔名**的輸出（`files_with_matches`），**`path` 給該日檔的絕對路徑**（`OUTPUT_ABS` 加上清單裡的相對路徑），不要給目錄：歸檔目錄在 `.gitignore` 裡，從上層目錄搜尋時會被略過。`<chat_id>` 用清單路徑開頭的整數。**不要用 Read 讀日檔**，也不要用會印出比對內容的模式，那會把訊息內容帶進對話：

1. 要核對的每個檔案（相對於 `OUTPUT_ABS`）都存在（第 2 項的 Grep 有列出它，就表示存在）。
2. 每個檔案開頭的 frontmatter 是這個聊天的：以多行模式搜尋 `\A---\nchat_id: <chat_id>\n`，該檔案要出現在結果裡。
3. `newest_message_id` 不是 null 時，`newest_message_file` 裡有一整行 `<!-- msg:<newest_message_id> -->`：搜尋 `^<!-- msg:<newest_message_id> -->$`，該檔案要出現在結果裡。內文開頭是 `<!--` 的行都被加了反斜線，所以這一行只能是工具寫的錨點。

任一項不通過，這個聊天就是核對失敗：報告寫出缺少的檔案、`chat_id` 不符的檔案或找不到的錨點，書籤不前進。

## Step 6：更新索引

每個有 manifest 的聊天：

- `pending_media`：manifest 的 `source` 是 `local-cache` 時**保持原值**，不要換成空的清單，因為這次沒有嘗試下載任何媒體；其他時候設成 manifest 的 `media_failed_ids`（書籤有沒有前進都一樣）。重試時 TDLib 說訊息已經不存在的 id 列在 `media_gone_ids`、不在 `media_failed_ids` 裡，所以會離開 `pending_media`，不再重試。
- 書籤：**只有** `bookmark_safe` 是 true、Step 5 通過、而且 `newest_message_id` 不是 null，才把 `last_message_id` 設成 `newest_message_id`。其餘情況保持原值（原本沒有就繼續沒有）。
- 記下 `utc_offset` 與 `last_run`（欄位見 Step 2；`media_skipped`、`media_failed` 與 `media_gone` 記數量，manifest 沒有 `media_gone_ids` 時 `media_gone` 記 0；`undated_messages_skipped`、`unsent_messages_skipped` 與 `upgraded_messages` 照抄，沒有這個欄位時記 0；`reason` 是 `bookmark_unsafe_reason`，核對失敗時寫 `check-failed`；`at` 用 `date +%Y-%m-%dT%H:%M:%S%z`）。

寫入時先用 Write 寫到同目錄下一個這次才用的暫存檔（例如 `index.json.<隨機字串>.tmp`），再 `mv -f '<暫存檔>' '<INDEX_FILE>'`（依 Step 1 的引號規則），中途失敗不會留下寫一半的索引，兩個 session 也不會共用暫存檔。索引所在的目錄不存在時先建立（同樣用單引號）。不要同時在同一個 workspace 跑兩個 `/archive-telegram`：兩邊各自讀寫索引，後寫的會蓋掉先寫的書籤。

## Step 7：報告

每個聊天一段，用 `label`（沒有就用 `chat_id`）當標題，寫出：

- 新訊息數、其中帶媒體檔（照片、影片、文件、音訊、語音、影片訊息、動圖、貼圖）的訊息數
- `upgraded_messages` 大於 0 時：幾則先前從本機快取寫入的暫時區塊換成了完整版本（不算在新訊息數裡）
- 媒體：下載了幾個；略過的每一個寫 message id 與大小（MB）；下載失敗幾個（下次會自動重試）；訊息已經不存在（例如被刪除）、不再重試的幾個（`media_gone_ids`，有這個欄位且不是空的時）；本機快取歸檔時待補的數量（`media_pending_local_cache`）
- manifest 的 `warning` 指出 Step 2 沒有探測過的工作樹時（Step 4）：寫出那個工作樹的路徑，說明沒有確認 git 會忽略這個聊天的檔案、它們可能被 commit，請使用者把這個聊天的目錄加進那個 repo 的 `.gitignore`，或把歸檔移到別處
- `undated_messages_skipped` 大於 0 時：幾則訊息因為本機快取沒有日期而沒有寫入（之後透過 TDLib 再跑會補上）
- manifest 有 `unsent_messages_skipped` 時：幾則訊息因為沒有送到 Telegram（還在傳送，或傳送失敗）而沒有寫入（0.11.0 之後的 binary 才有這個欄位；0.11.0 以前的 binary 會把這種訊息寫得像已送出的一樣）
- 書籤：前進到哪個 id；沒前進時寫原因與下一步：

| 原因 | 說明與下一步 |
|------|--------------|
| `stopped_reason: flood_wait` | Telegram 限制請求頻率，要求等待 `retry_after_seconds` 秒（TDLib 已先自行等過一段時間）。已寫入的檔案保留，書籤沒前進；過了這段時間再跑一次。重跑會從最新訊息重新翻頁，已載入過的頁通常由 TDLib 的本機資料庫回答、已寫入的訊息不會重複；長歷史的第一次歸檔可能要跑幾次（#74） |
| `stopped_reason: no-progress` | 歷史翻頁沒有進展，歸檔可能不完整。書籤沒前進；再跑一次，仍發生就回報 issue |
| `not-synced` | TDLib 還沒和 Telegram 同步完成，可能缺少最新訊息。書籤沒前進；稍後再跑 |
| `pending-message` | 範圍裡有訊息還在傳送（0.11.0 之後的 binary）。它送出後會換一個 id，可能比這次最新的訊息小，書籤現在前進就會漏掉它。書籤沒前進；等它送出或失敗後再跑，已寫入的訊息不會重複 |
| `local-cache` | 使用者要求從本機快取歸檔，或使用者沒有要求、但歸檔時 TDLib 在別的 process 手上：同步程序沒有接手時寫出工具說的原因，並請使用者確認同步程序還在跑；沒有寫原因時，說 TDLib 被另一個 process 拿走，等它放開。兩種都寫出哪些聊天這次沒有歸檔，並請使用者再跑一次。沒有下載媒體，寄件人寫成 `User <id>`、沒有說明文字；這次寫入的區塊是暫時的，之後透過 TDLib 再跑同一段範圍時會換成完整版本（報告寫出升級的數量）並補上媒體檔（#72）。manifest 沒有 `upgraded_messages` 欄位時，binary 是 0.9.0 或更早：這次寫入的區塊沒有暫時標記，之後不會被換成完整版本，報告要照這樣寫 |
| `check-failed` | Step 5 的哪一項失敗、是哪個檔案 |
| `sync_process_unavailable` | 同步程序在回答之前斷線，歸檔可能只寫了一部分。書籤沒前進，再跑一次是安全的；請使用者先確認同步程序還在跑 |
| 其他工具錯誤 | 錯誤的 `type` 或訊息 |

略過的大檔不會因為之後調高 `max_media_mb` 就自動補抓（它們在書籤之前）。需要時用 `download_message_media`（`chat_id`、`message_id`、`output_dir` = `OUTPUT_ABS`）單獨下載。

範例：

```
專案群組（123456789）
  新訊息 12 則，其中 3 則帶媒體
  媒體：下載 2、略過 1（7000：49.6 MB）、失敗 1（下次重試）、訊息已不存在 1（不再重試）
  書籤：9000 → 9112

123456780
  新訊息 40 則（未完成）
  書籤：沒有前進。Telegram 要求等待 420 秒，之後再跑一次 /archive-telegram 即可接續
```

報告不引用任何訊息內容、說明文字或寄件人名稱。

## 注意

- 群組升級成超級群組後 `chat_id` 會變（變成 `-100` 開頭）。舊目錄保留，把設定檔的 `chat_id` 改成新的，新目錄從頭歸檔（或設 `since`）。
- 不要在 MCP server 執行時同時使用 `telegram-all` CLI（同一個帳號會開出兩個 TDLib session）。`telegram-all sync run` 例外：它本來就是給所有 session 共用的。
- 同步程序（0.11.0 之後的 binary）由使用者決定要不要裝：`telegram-all sync install` 讓 launchd 在每次登入時執行它，`telegram-all sync uninstall` 結束並移除它。不要自己執行這兩個指令，也不要用 `kill` 結束它（launchd 會再啟動它）。要看它的狀況用 `telegram-all sync status`，這個指令只讀不改。
- 日檔與媒體只有擁有者能讀寫（目錄 0700、檔案 0600）。媒體保留寄件人取的檔名與副檔名，是不可信的檔案；新存的媒體帶 macOS 的 quarantine 屬性，從 Finder 打開時 Gatekeeper 會檢查（加上這個屬性之前存下的檔案沒有）。
- 索引沒有檔案清單：每次執行的 manifest 列出這次寫入的檔案，Step 5 逐一核對，取代 /archive-mail 那種「所有檔案都在索引裡」的核對。
