## Context

- `TDLibProcessLock` 保證同一時間只有一個程序開 TDLib。server 與 `telegram-all` 都先拿這把鎖（#58、#61）。別的程序持有時，server 的 `handleWhileTDLibIsHeld` 已經把讀取工具交給本機讀取器，所以常駐程序只要拿同一把鎖，讀取就不必另外改路由。
- 本機讀取器只檢查**自己連結的** TDLib 版本，當成寫入端版本的代理。寫入端換成另一個程序之後，這個代理就不成立。
- 同步狀態（`TDLibSyncState`）只存在持有 TDLib 的程序裡。
- 計畫是 #62 的 2026-10-27 留言，2026-10-28 的 Decision 採用。它的前提（#61、同時只允許一個 `logout`）都已經在 main 上。

## Goals / Non-Goals

**Goals:**

- 一個常駐程序獨佔 auth key，一直把資料寫進 `db.sqlite`。
- 其他程序看得出資料多新、寫入端是哪個版本、同步程序還在不在跑。
- 歸檔與媒體下載在同步程序持有 TDLib 時照樣能用，書籤照樣能前進。

**Non-Goals:**

- 移除寫入工具與 auth 工具、server 不再自己開 TDLib（後續的 change C）。
- MCP binary 拿掉 TDLib（change D，#67）。
- `get_me`、`get_user`、`get_contacts`、`get_chat`、`get_chat_members` 的讀取路徑。
- 其他 repo。
- 讓使用者設定間隔、路徑或重試次數。

## Decisions

### 狀態檔是 owner 檔旁邊的一個 JSON，用鎖來判斷它算不算數

檔名是 `che-telegram-all-mcp.tdlib.sync.json`。程序當掉之後檔案還在，而且帶著最後的心跳時間；socket 做不到這點。

檔案本身不能證明有人持有 TDLib，所以每個讀的人都先問鎖：只有鎖的持有者就是檔案寫的那個 PID 時，檔案才算數。其他情況（沒有檔案、檔案壞掉、鎖在別人手上）一律照沒有同步程序時的行為，所以既有的行為與測試都不變。

排除的做法：把狀態寫進 owner 檔。舊版的 server 會讀那個檔，內容只能是一個 PID。

### 心跳 10 秒、超過 60 秒算沒在跑、需要登入時隔 300 秒再試

- 心跳與等鎖共用 10 秒的節拍：一次 `flock` 與一次小檔案的寫入，成本很低。
- 60 秒是六次心跳，短暫的停頓不會誤報。Mac 睡眠時心跳也會停，醒來後第一次心跳之前可能誤報幾秒。
- 需要登入時 300 秒：每次開 TDLib 都會佔住鎖幾秒，太密會擋到正在登入的人。人用 `auth_run` 登入時，那個 session 會一直持有鎖到閒置為止，同步程序在那之後才接手。
- 這三個數字是估計，不是量測，也不開放設定。

心跳時間用 Unix 秒，因為要跨程序比較；迴圈自己的計時用單調時鐘，改系統時間不會影響它。

### 主迴圈建立在 TDLibLifecycle 上，不另寫開關與鎖

`SyncProcess` 用 `idleTimeout: nil` 的 `TDLibLifecycle`：拿鎖、開、關、關完才放鎖都是它現有的行為與測試。迴圈每一輪向它要 client：

1. 別人持有鎖：寫 `waiting`，下一個節拍再試。狀態檔寫的正是持有者時不寫，免得第二個同步程序蓋掉第一個的檔案。
2. 拿到 client：等授權離開過渡狀態（最多 60 秒）。`ready` 就寫 `syncing`；其他狀態寫 `needs_login`、關閉 TDLib、放鎖，300 秒後再試。
3. 開不起來（例如沒有 API 憑證）：同 2，授權狀態寫 `waitingForParameters`，原因寫到 stderr。

`needs_login` 不分「從來沒登入」與「中途被登出」，因為處理方式相同。關閉沒有完成時，lifecycle 會留著鎖與 client，之後那一輪會拿到同一個 client、再關一次。

時鐘、睡眠與寫檔都是注入的，所以測試不必真的等待。

### 同步程序不自己登入

server 的 client 會自動送出環境變數或 Keychain 裡的電話號碼與 2FA 密碼。同步程序每 300 秒開一次 TDLib，照做的話會每 300 秒讓 Telegram 送一次登入碼。所以 `TDLibClient` 多一個 `autoFire` 參數；關掉之後，client 自己什麼都不送，環境變數與 Keychain 都不看，API 憑證由同步程序明確設定。登入仍然由人用 `auth_run` 或 `telegram-all auth-*` 完成。

### API 憑證是另一個型別

launchd 啟動的程序沒有 wrapper 匯出的變數，所以同步程序要自己讀 Keychain。`KeychainCredential` 只有電話號碼與 2FA 密碼，現有的測試與說明都以此保證 server 讀不到 API 憑證。所以另外加 `KeychainAPICredential` 與它自己的 protocol，`SecurityCLICredentialSource` 兩個都實作，共用同一段執行 `security` 的程式。

環境變數與 Keychain 不混用：兩個值必須來自同一個來源，免得配出不屬於同一個 app 的一對。

### user_version 由同步程序在授權完成後讀一次

它需要 `td.binlog` 裡的金鑰。TDLib 用 POSIX 的檔案鎖保護 `td.binlog`，而同一個程序關掉那個檔案的任何一個 descriptor 都會放掉那把鎖，所以金鑰在開 TDLib **之前**就讀好。之後只開 `db.sqlite`：TDLib 與讀取器用的是 TDLibFramework 裡同一份 SQLite，同一個程序開兩條連線是 SQLite 支援的用法。

讀不到時寫 null（例如這次啟動前還沒登入過）。這個欄位只供參考：讀取器仍然直接從 `db.sqlite` 讀 `user_version` 來檢查。

### 只轉交兩種有型別的請求

socket 只認得歸檔與媒體下載。這兩個動作只讀 Telegram、只寫本機檔案。沒有「呼叫某個工具」的請求，寫入工具因此過不去。

- **位置**：`~/.cache` 不一定只有本人能進，所以 socket 放在它底下自己的 0700 目錄，權限 0600，再檢查 peer uid。client 也檢查對方的 uid。名稱取短，因為 Unix socket 的路徑最多 103 bytes；放不下時不截斷，改成沒有 socket。
- **格式**：一個連線一個請求、一個回答，各是一行 JSON。回答有三種：結果、工具自己的錯誤、拒絕（沒有執行）。server 靠這個區別決定要不要改用原本的做法。
- **兩個請求同時來**：依序執行。拒絕第二個會讓另一個 session 的歸檔變成快取歸檔，而排隊只要一個迴圈。
- **路徑規則檢查兩次**：server 先查，同步程序執行前再查一次。規則因此從 server 移到 `TelegramAllLib`，兩邊用同一份。

沒有送到時（socket 不在、沒有人接、心跳過期、被拒絕），兩個工具照其他程序持有 TDLib 時的做法，並說明原因：歸檔改用快取，書籤不前進，寫出的區塊是暫時的，下一次經 TDLib 會換掉；媒體回 `tdlib_in_use`。已經送出而連線斷掉時不同：請求可能還在跑，所以回 `sync_process_unavailable`，不另外寫一份。

這取代了第一步寫的「連不上時一律回 `sync_process_unavailable`」：同步程序沒有接手的時候，結果與今天相同，比多一種錯誤好懂。

### 結束時先關 TDLib

SIGTERM 與 SIGINT 只取消主迴圈的工作；關閉由迴圈的結尾做，不在訊號處理裡做。正在執行的歸檔先有 5 秒可以結束，之後關閉最多等 30 秒，所以 launchd 的 plist 要把 `ExitTimeOut` 設成 40 秒（預設 20 秒會在關閉途中被 SIGKILL）。5 秒不是 30 秒，因為兩個 30 秒加起來會超過 40 秒；長的歸檔多等 25 秒通常也做不完，而且中斷是安全的。

### launchd agent：一個檔案、先說再做

- plist 的 Label 是 `io.github.psychquant.che-telegram-all-mcp.sync`，由只看引數的純函式產生，所以環境裡的東西進不去。`KeepAlive` 讓它結束後再啟動，因此「怎麼結束同步程序」的訊息要說 `telegram-all sync uninstall`，不能只說 SIGTERM。
- stderr 寫到 `~/Library/Logs/che-telegram-all-mcp.sync.log`。launchd 不會保留沒有指定去處的 stderr，而同步程序只在那裡說為什麼需要登入。內容只有狀態改變時的一行，不含秘密。
- `launchctl bootout` 在程序還沒結束時會回非零，`launchctl print` 的文字不是給程式讀的，所以只看 `print` 的結束碼：等到 launchd 沒有這個 job，最多 45 秒。
- 只認自己寫的檔案（一般檔案、同一個 Label、引數是 `<路徑> sync run`）；同名的別的檔案不讀懂、不覆寫、不刪除。
- 載入失敗就刪掉剛寫的檔案。留著的話，下次登入會自己啟動一個使用者以為沒裝成的程序。

### 安裝之前先查登入

同步程序不登入，launchd 又沒有環境變數，所以缺一樣就會裝好一個永遠在 `needs_login` 的 agent。API 憑證只查 Keychain。登入狀態：同步程序正持有 TDLib 時看狀態檔，否則拿同一把鎖、以 `autoFire: false` 開一次 TDLib 再關掉。別的程序持有時無從得知，所以拒絕並說出是誰，而不是照裝。

考慮過只檢查 TDLib 的資料庫在不在：登出過的帳號也有資料庫，會誤判。

### release 帶 `telegram-all`，不帶版本號

`telegram-all` 沒有 `--version`：版本號在 `CheTelegramAllMCPCore`，CLI 不依賴它，另外寫一個會多一個要同步的地方。它與 `CheTelegramAllMCP` 出自同一次建置，release 的 tag 就是它的版本。建置改以 `--help` 確認它啟動得了，簽章前後各一次。plugin 的 wrapper 不下載它，README 寫手動下載與核對 sha256。

### 量測：只讓 TDLib 開著，新訊息會不會寫進 db.sqlite

2026-12-27 用真的 session 量過一次：一個程序持有已授權的 TDLib，開好之後不再發任何請求；另一個程序用本機讀取器輪詢。

| 項目 | 數字 |
| --- | --- |
| 輪詢次數（全部由本機快取回答） | 170 |
| 這段時間內到的訊息 | 12 |
| 讀取器讀到的 | 12（漏掉 0） |
| 到達後多久讀得到 | 最短 0.3 秒、中位數 2.5 秒、最長 3.7 秒 |
| 讀取器一輪要多久 | 約 0.2 秒 |

結論：TDLib 只要開著，就會自己把新訊息寫進 `db.sqlite`，幾秒內讀得到。所以主迴圈**不**主動載入聊天清單或最新訊息。

這次量測沒有涵蓋：TDLib 沒有開著的期間錯過的訊息、長時間離線之後的補齊，以及沒有新訊息的聊天。樣本只有 12 則。

## Implementation Contract

**第一步**

- `telegram-all sync run` 在前景執行，直到 SIGTERM 或 SIGINT；結束碼 0，TDLib 沒關成時 1。狀態改變時在 stderr 寫一行，不含任何秘密。
- 狀態檔的欄位、狀態、權限與時間規則照 `telegram-sync-process` 的 requirement。
- `LocalTDLibReader` 的版本檢查、來源說明、`auth_status`、`tdlib_in_use` 與 `telegram-all` 的「in use」訊息在同步程序持有 TDLib 時改變；其他情況逐字不變。
- 驗收：各 requirement 的 Example 都有帶標記的測試，全部用 fake、注入的時鐘與暫存目錄。

**第二、三步**

- 轉交、launchd、release、skill 與文件，照 tasks.md 的 6 到 9。
- launchd 與 Keychain 的真實行為沒有測試：`launchctl`、目錄、時鐘與 Keychain 在測試裡都是假的。RELEASING.md 列出第一次發布時要在真的帳號上看的事。

**範圍外**

- Non-Goals 列的項目。不改既有工具的名稱與參數。

## Risks / Trade-offs

- [同步程序停了，每個 session 都讀到舊資料] → 心跳過期時，每個快取回答與 `auth_status` 都會說；TDLib 沒有人持有時，server 照舊自己開它。
- [第一步完成、第二步未完成時，`auth_status` 已經會回 `ready`，而歸檔仍然走快取] → 三步在同一個 change 裡、同一次 release 出去；第一步不單獨發布。
- [同步程序當掉，之後另一個程序剛好拿到同一個 PID 又持有鎖] → 會被誤認成同步程序，但心跳是舊的，所以會說它看起來沒在跑。機率很低，接受。
- [讀 Keychain 時跳出授權視窗，沒有人按] → 用 `/usr/bin/security` 讀，與 wrapper 相同；10 秒逾時，之後照 300 秒再試。
- [`db.sqlite` 的第二條連線影響 TDLib] → 唯讀、只讀一個 pragma、每次開 TDLib 只做一次。

## Migration Plan

不安裝 agent 就沒有任何改變。安裝之後要退回：`telegram-all sync uninstall`，資料庫與登入都不動。

## Open Questions

(none)
