## 1. 共用的送出結果

- [x] 1.1 （requirement: The tools wait for each file's send result）建立失敗結果時一律經 `SendOutcome.failure(code:message:)`，code 406 的訊息為空字串；`SendResultUpdate.read` 與 `TDLibClient.immediateOutcome` 的失敗分支都改用它。驗證：先寫並看到失敗的測試帶 `spec-example: telegram-file-sending / Code 406 drops the failure message`，三列都成立；既有 `SendResultWaiterTests`、`SendReportTests` 照樣通過。
- [x] 1.2 [after: 1.1] 新增 `SendSettle.settle`：給定每則訊息的送出狀態、暫時 id、`SendResultWaiter` 與逾時，回傳每則的 `SendOutcome`；`TDLibClient.sendFiles` 改用它，回報格式不變。驗證：先寫並看到失敗的測試帶 `spec-example: telegram-all-lib / Settle mixes immediate, awaited and timed-out results`；既有傳檔測試（`SendFilesContentTests`、`SendReportTests`）照樣通過。
- [x] 1.3 新增 `SendSettle.respond`：訊息物件加上 outcome，`sent` 換新 id 並加 `status`，`unconfirmed` 保留暫時 id 並加 `status` 與 `note`，`failed` 與 `deleted` 丟出錯誤。驗證：先寫並看到失敗的測試帶 `spec-example: telegram-all-lib / Text send outcomes become answers`，四列都成立。

## 2. send_message

- [x] 2.1 [after: 1.2, 1.3] （requirement: send_message answers after the send result）`TDLibClient.sendMessage` 接受逾時，送出後經 `settle` 與 `respond` 才回答；`send_message` 工具加 `timeout_seconds`（1–1800，預設 60）與說明，失敗與刪除以錯誤結果回報。驗證：先寫並看到失敗的參數測試帶 `spec-example: telegram-all-lib / Send timeout arguments`；工具說明提到 `status` 與 `unconfirmed` 的測試通過。
- [x] 2.2 [after: 2.1] （requirement: CLI send attaches files）CLI `send` 的文字路徑走同一個 `sendMessage`；`--timeout` 省略時文字 60 秒、傳檔 300 秒；失敗時以非 0 結束；`unconfirmed` 的輸出說明程式已結束、先到對話確認。驗證：先寫並看到失敗的測試帶 `spec-example: telegram-all-cli / send resolves the default timeout`；既有 `SendCommandTests` 照樣通過（`timeout` 的斷言改看解析後的等待秒數）。

## 3. forward_messages

- [x] 3.1 新增以原始查詢呼叫 TDLib、拿回 JSON 的請求函式，TDLib 回 `error` 時照 `tdlibCall` 的規則丟出（code 406 訊息為空）。驗證：對回 `error` 的 JSON 與一般 JSON 的轉換測試通過。
- [ ] 3.2 [after: 3.1] 新增 `ForwardResult`：逐則讀 `forwardMessages` 的原始回答，`null` 是不能轉傳，非 null 的先讀 id、chat_id、送出狀態，再試著解完整的 `Message`。驗證：先寫並看到失敗的測試帶 `spec-example: telegram-all-lib / Forward result with a null entry is read per message` 與 `spec-example: telegram-all-lib / Forwarded entry without decodable fields keeps its result`。
- [ ] 3.3 [after: 1.2, 1.3, 3.2] （requirement: forward_messages reports each message's result）組成轉傳報告：陣列順序同 `message_ids`，每項 `source_message_id` 與 `status`，`sent` 帶新 id，其他帶 `error` 或 `note`；`TDLibClient.forwardMessages` 改用原始查詢、`settle` 與這份報告，TDLib 接受請求後不回報為錯誤；`forward_messages` 加 `timeout_seconds` 與說明。驗證：先寫並看到失敗的測試帶 `spec-example: telegram-all-lib / Forward report keeps the input order`；`Send timeout arguments` 的測試也涵蓋 `forward_messages`。

## 4. 文件

- [ ] 4.1 [after: 2.2, 3.3] 兩份 README 與 `send`、`telegram-messaging` 兩個 skill 寫明：送文字與轉傳會等結果、`status` 的意思、`unconfirmed` 時先確認再重送或編輯、`timeout_seconds` 與 CLI `--timeout` 的預設；兩份 CHANGELOG 的 `[Unreleased]` 記下行為變更。驗證：內容審閱；plugin 測試腳本（`tests/che-telegram-mcp/*.sh`）全部通過。

## 5. 維護者驗收

- [ ] 5.1 [after: 4.1] 維護者用真實帳號送一則文字、轉傳一則不能轉傳的訊息與一則可以轉傳的訊息；驗證：文字回 `status` "sent" 且 `id` 是對話裡那則訊息的 id；轉傳回兩項，各自是 `failed` 與 `sent`。此項不在這次 PR 內完成，與 #116 尚未做的真實傳送一起追蹤。
