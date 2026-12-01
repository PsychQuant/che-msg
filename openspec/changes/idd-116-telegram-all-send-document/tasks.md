## 1. 送出前的檢查與計畫（純邏輯，不經 TDLib）

- [x] 1.1 路徑檢查做成獨立的純函式 `SendFileCheck`：接收路徑、注入的家目錄與環境變數，只接受解開 symlink 後是一般檔案、且不在 8 項受保護目錄（不分大小寫、逐元件比對）內的絕對路徑，回傳第一個不合格項目與原因（`not absolute`、`not found`、`not a regular file`、`in a protected directory`）。驗證：新測試涵蓋 Example「A path under the ssh directory is refused」「A symlink into the server data directory is refused」「Letter case does not get past the list」「Non-file entries are refused」，每個測試帶 `spec-example: telegram-file-sending / <Example title>` 標記，`swift test` 通過。（Requirement: Paths are checked before anything is sent）
- [x] 1.2 影像判讀與送出計畫分開：`ImageProbe` 以 ImageIO 讀出位元組數與寬高，讀不出影像的檔案被 `send_photo` 的計畫以 `not an image` 整次拒絕。驗證：測試 Example「Non-image entry stops send_photo」（以 ImageIO 寫出的小 PNG 與一個非影像檔），帶標記，`swift test` 通過。[after: 1.1]（Requirement: send_photo accepts only images）
- [x] 1.3 `SendPlan` 依輸入順序把相同送出形式的連續項目合成一段、每段切成至多 10 個一組，caption 只放第一組第一個檔案，照片超過 10 MB／寬加高 10000／長寬比 20 時改送原檔並記下 `fallback_reason`，`compress: false` 一律送原檔。驗證：測試 Example「Photo send form follows the limits」「Twelve documents make groups of ten and two」「A fallback photo splits the photo run」（以注入的 probe 結果），帶標記，`swift test` 通過。[after: 1.2]（Requirement: Photos outside the compressed-photo limits are sent as files; Files are sent in groups of at most ten）

## 2. 送出結果的等待

- [x] 2.1 送出結果的等待以暫時訊息 id 對應：`SendResultWaiter` actor 記錄 `sent`／`failed`／`deleted`，對一組 id 等待並在逾時時回 `unconfirmed`；先到的結果先暫存，超過 1 小時沒人取用的在下一次記錄時清掉。驗證：測試 Example「Result before registration is matched」「Missing result becomes unconfirmed at the timeout」「Failure and deletion are matched to their files」，帶標記，`swift test` 通過。（Requirement: The tools wait for each file's send result）
- [x] 2.2 update 路由加在 client 的 update callback，以最小解碼器讀送出結果：`updateMessageSendSucceeded`、`updateMessageSendFailed`、`updateDeleteMessages`（`from_cache` 為 false）轉給 waiter，其他 update 照舊交給 `handleUpdate`。驗證：測試 Example「Send-result update JSON is read by the send-result reader」，帶標記，`swift test` 通過。[after: 2.1]（Requirement: The tools wait for each file's send result）
- [x] 2.3 工具回傳不因個別檔案失敗而成為錯誤：`SendReport` 依輸入順序列出每個檔案的 `status`、`sent_as`、`message_id`、`fallback_reason`、`error`、`note`，加上 `summary` 計數；某組被拒絕時該組與之後各組記為 `failed`。驗證：測試 Example「Mixed outcome report keeps input order」，帶標記，`swift test` 通過。[after: 2.1]（Requirement: Results are reported per file）

## 3. TDLib 送出與 MCP 工具

- [x] 3.1 `TDLibClient.sendFiles` 先讓 TDLib 認得該對話（呼叫既有的 `knownChat`），依計畫逐組以 `sendMessage`（1 個）或 `sendMessageAlbum`（2 到 10 個）送出 `inputMessageDocument`／`inputMessagePhoto`（`inputFileLocal`），收集暫時 id 後等待結果並產生報告；某組送出時拋錯就停止送後面的組。驗證：`swift build` 通過；送出內容的組成由單元測試檢查，「先讓 TDLib 認得該對話」由既有的靜態檢查涵蓋（Example「sendFiles loads the chat before its first request」）；真實傳送不寫自動化測試。[after: 1.3, 2.2, 2.3]（Requirement: File sending follows the client's existing chat and lifecycle rules）
- [x] 3.2 MCP 工具 `send_document`、`send_photo`：工具定義（參數、描述含「cannot be recalled」）、參數解析（`paths` 非空、`timeout_seconds` 1 到 1800、預設 300）、檢查失敗回 MCP 錯誤；既有工具名單測試（以 `XCTAssertEqual` 比對完整名單）加入兩個名稱。驗證：測試 Example「Tool list includes both file-sending tools」「Timeout outside 1 to 1800 is refused」「Held TDLib refuses send_document and send_photo」（TDLib 被占用時的路由已由「不在 `localReaderTools` 就回 `tdlib_in_use`」涵蓋；依設計「既有 spec 的列舉不改，由新 capability 明文綁定」，不改 lifecycle 與 lib 的既有 spec），帶標記，`swift test` 通過。[after: 3.1]（Requirement: File-sending tools are offered; File sending follows the client's existing chat and lifecycle rules）

## 4. CLI 與文件

- [x] 4.1 CLI 與 MCP 共用同一套送出流程：`telegram-all send` 加入可重複的 `--file`、`--photo`、`--no-compress`（只能搭配 `--photo`）、`--timeout`；有 `--file` 時文字成為選填的 caption，沒有 `--file` 時維持原本的文字訊息。驗證：解析測試 Example「send parses repeated file options」「send without text or files is a usage error」，帶 `spec-example: telegram-all-cli / <Example title>` 標記，`swift test` 通過。[after: 3.1]（Requirement: CLI send attaches files）
- [x] 4.2 送出確認的清單寫進 README 與 send skill：plugin README 與 `send` skill 在點名 `send_message` 不預先核准、建議 ask 規則的地方，以完整工具名稱加入 `send_document` 與 `send_photo`，並說明傳出的檔案收不回。驗證：測試 Example「README ask-rule list names both file-sending tools」讀取 README 檢查兩個完整工具名稱，帶標記，`swift test` 通過。（Requirement: The send skill and README keep file sending behind confirmation）
