## Context

`telegram-all` 以使用者本人的帳號（TDLib）操作 Telegram。目前只有 `send_message` 送文字：`TDLibClient.sendMessage` 組 `inputMessageText` 後回傳 TDLib 給的訊息物件，那時訊息的狀態是「送出中」（`messageSendingStatePending`），之後的成功或失敗由 `updateMessageSendSucceeded`／`updateMessageSendFailed` 另外通知，而 `TDLibClient.handleUpdate` 只處理登入與連線狀態，沒有人接這兩個 update。TDLibKit 1.5.2 已有 `inputMessageDocument`、`inputMessagePhoto`、`inputFileLocal` 與 `sendMessageAlbum`（一組 2 到 10 個；文件只能和文件同組；caption 每個檔案各一份）；`inputMessagePhoto` 規定 10 MB、寬加高 10000、長寬比 20 的上限，且寬、高為必填。

需求與 8 個決策點已在 PsychQuant/che-msg#116 定案（decision comments 7310213901、7311317920）。

## Goals / Non-Goals

**Goals:**

- `send_document`、`send_photo` 兩支 MCP 工具，以及 CLI `send --file`，行為與使用者在用戶端操作一致：一次多檔、caption 同一則、照片預設壓縮。
- 傳送前完整檢查，任何一個檔案不過就整次不送。
- 逐檔回報送出結果，結果以 TDLib 的 update 為準，而不是 `sendMessage` 的回傳。

**Non-Goals:**

- 不改 `send_message` 的行為；它也不等送出結果，另由 #130 處理（本 change 的等待機制做成它之後可以沿用的形式）。
- 不支援影片、音訊、語音訊息、貼圖的專屬送法；這些檔案用 `send_document` 當檔案送。
- 不做縮圖、剪裁、旋轉、加貼圖等用戶端的編輯功能。
- 不做真實傳送的自動化測試；端到端驗證需要持有 TDLib 資料庫，且是對外送出，不放進測試套件。

## Decisions

### 路徑檢查做成獨立的純函式

`SendFileCheck` 接收路徑、家目錄與環境變數，回傳檢查過的檔案或第一個不合格的項目與原因。家目錄與環境變數由呼叫端注入，測試可以用暫存目錄扮演家目錄，不必碰真的 `~/.ssh`。比對方式：檔案路徑以 `realpath` 解開所有 symlink；8 個受保護目錄以存在的最長前綴解開 symlink（不存在的目錄也解開它的上層，例如 macOS 暫存目錄的 `/var` 實為 `/private/var`）；以路徑元件逐一比較、不分大小寫。替代方案「只比對字面路徑」會被 symlink 繞過，不採用。字串比對之外，再以裝置與 inode 比對上層目錄：APFS 的 firmlink（`/System/Volumes/Data/Users/...`）與 `~` 底下是同一個目錄，`realpath` 卻保留兩種不同的字串。hard link 與「檢查之後換檔」不在防範範圍：做得到這兩件事的程序本來就能直接複製檔案，路徑檢查擋不住；TDLib 的 `inputFileLocal` 也只接受路徑，無法從檢查過的 file descriptor 上傳。

### 影像判讀與送出計畫分開

`ImageProbe` 只負責讀出位元組數、寬、高（用 ImageIO 的 `CGImageSource`）；`SendPlan` 是純函式，依檢查過的檔案、送法（document／photo 與 compress）、caption 與 probe 的結果，產生分組。分組規則：依輸入順序，把相同送出形式的連續項目合成一段，每段再切成至多 10 個一組；1 個的組用單則訊息，2 到 10 個用 album；caption 只放第一組的第一個檔案，`reply_to_message_id` 只套第一組。照片超過上限時改用 document，記下 `size`、`dimensions` 或 `aspect_ratio`（依此順序取第一個成立的）。這樣分組與上限都能不經 TDLib 測試。

### 送出結果的等待以暫時訊息 id 對應

`SendResultWaiter` 是一個 actor：`record(_:)` 收下某個暫時 id 的結果（`sent` 帶新 id、`failed` 帶錯誤、`deleted`），`results(for:timeout:)` 等一組 id 的結果，逾時的回 `unconfirmed`。對應鍵用 update 裡的 `old_message_id`，也就是 `sendMessage`／`sendMessageAlbum` 回傳訊息的 `id`。不取消逾時的上傳：逾時只代表沒等到通知，檔案可能已經送出。

### 先到的結果先暫存

update 由 TDLib 的接收執行緒送進 client 的 update callback，可能比工具拿到暫時 id、開始等待更早。waiter 對尚未有人等待的 id 也先記下結果，等待開始時直接取用。為避免與本工具無關的訊息（例如 `send_message` 的結果）無限累積，記下超過 1 小時仍沒人取用的結果會在下一次 `record` 時清掉。

### update 路由加在 client 的 update callback，以最小解碼器讀送出結果

client 收到 TDLib 的原始 JSON 後，先檢查 bytes 裡有沒有 `updateMessageSend` 或 `updateDeleteMessages`，有才用只含所需欄位的最小解碼器（`@type`、`old_message_id`、`message.id`、`message.chat_id`、`error`、`chat_id`、`message_ids`、`from_cache`）讀出送出結果交給 waiter，之後照舊解成 TDLibKit 的 `Update` 給 `handleUpdate`。不經 `Update`：完整解碼要解出整個 `Message`，任何一個無關欄位解不出來，整個 update 就在既有的「忽略解碼錯誤」裡消失，檔案只會在逾時後變成 `unconfirmed`，看不出原因。`from_cache` 為 true 的刪除只是快取移除，不記為 `deleted`。對應鍵是對話 id 加暫時訊息 id。

### 工具回傳不因個別檔案失敗而成為錯誤

檢查失敗（任何檔案不合格、參數錯誤）是 MCP 錯誤，什麼都沒送。開始送出之後，即使有檔案失敗，結果也不是 MCP 錯誤，而是逐檔列出狀態，加上 `summary` 計數，讓呼叫端照實回報、不誤判成「全部沒送」。某一組被 TDLib 拒絕建立時，該組與之後尚未送的組全部記為 `failed`，不再送後面的組，避免在部分失敗後繼續擴大送出範圍。

### CLI 與 MCP 共用同一套送出流程

CLI `send --file` 與 MCP 工具呼叫同一個 `TDLibClient.sendFiles`，前面同樣走 `SendFileCheck` 與 `SendPlan`，印出同一份 JSON 報告。

### 送出確認的清單寫進 README 與 send skill

plugin README 與 `send` skill 原本點名 `send_message` 不預先核准、建議 ask 規則；新工具以完整工具名稱加進同一份清單。這是行為層的保護：漏列等於讓照文件設定的使用者在沒有確認的情況下傳出檔案。

### 既有 spec 的列舉不改，由新 capability 明文綁定

`telegram-all-lib` 的「A chat TDLib has not loaded is loaded by its id」列出所有帶 chat id 的方法；`telegram-tdlib-lifecycle` 的 routing 規則以「every other tool」涵蓋不由本機快取回答的工具，未同步提示以「tools that change data」排除寫入工具。新 capability 以「File sending follows the client's existing chat and lifecycle rules」一條 requirement 把新方法與新工具綁上這兩條規則。不改成 MODIFIED 的原因：這兩條 requirement 既有的 Example（建立對話的對照表、整張 routing 表）在 repo 裡都還沒有 `spec-example:` 標記的測試，改成 MODIFIED 會讓封存後的連結檢查要求替整張既有表格補測試，超出本 issue。代價是 lifecycle 的 routing 表 Example 沒有列出新工具；規範文字的「every other tool」仍然涵蓋它們。

## Implementation Contract

**可觀察的行為：**

- MCP 工具 `send_document`（`chat_id`、`paths`、`caption?`、`reply_to_message_id?`、`timeout_seconds?`）與 `send_photo`（另加 `compress?`，預設 true），描述含「cannot be recalled」。
- 檢查失敗：MCP 錯誤，訊息指出第一個不合格的路徑與原因（`not absolute`、`not found`、`not a regular file`、`in a protected directory`、`not an image`），或參數名稱（`paths`、`timeout_seconds`），沒有任何檔案送出。
- 成功送出的回傳 JSON：`{"chat_id": <int>, "files": [{"path", "status", "sent_as", "message_id"?, "fallback_reason"?, "error"?: {"code", "message"}, "note"?}], "summary": {"sent", "failed", "deleted", "unconfirmed"}}`，`files` 依輸入順序。
- `unconfirmed` 的 `note` 是 "still uploading or already sent; check the chat before sending again"。
- CLI：`telegram-all send <chat_id> [<text>] [--file <path> …] [--photo] [--no-compress] [--timeout <seconds>]`，有 `--file` 時印出同一份 JSON。

**驗收：**

- 每個 spec Example 都有一個帶 `spec-example:` 標記的測試，`swift test` 全部通過（基準為 285 個 XCTest、0 失敗）。
- `swift build` 通過。

**範圍：**

- 範圍內：上列兩支工具（參數在開啟 TDLib 之前檢查，同 #27 的既有工具）、CLI `send --file`、client update callback 讀三種送出結果、plugin README、`send` 與 `telegram-messaging` skill 的清單、server README 與 CHANGELOG、對應測試。
- 範圍外：`send_message` 的等待（#130）、影片與音訊的專屬送法、真實傳送的自動化測試、簽章發布（已安裝的 binary 要等發布才有新工具）。

## Risks / Trade-offs

- [結果在暫時 id 登記前就到] → waiter 先暫存所有結果，等待開始時直接取用；以 Example 測。
- [無關訊息的結果累積在 waiter] → 超過 1 小時沒人取用的結果在下一次記錄時清掉。
- [逾時的檔案其實已送出] → 回報 `unconfirmed` 並提示先到對話確認再重送；不取消上傳、不自動重送。
- [README 或 skill 漏列新工具，使用者照文件設定仍不經確認就傳檔] → 以測試檢查 README 含兩個完整工具名稱。
- [真實傳送與 caption 的實際顯示位置未經自動化驗證] → 完成後在「儲存的訊息」手動傳一次確認，未驗證前在回報中照實標明。

## Migration Plan

純新增工具與選項，不改既有工具。發布後需重新安裝 plugin 的 binary；回復方式是改用前一版的 binary。
