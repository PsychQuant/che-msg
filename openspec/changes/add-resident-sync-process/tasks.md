每個 Example 都有一個帶 `spectra-scenario:` 標記的測試。測試只用 fake、注入的時鐘與暫存目錄：不碰真的資料庫、Keychain、launchd 或網路。1 到 5 是第一步，6 到 9 是第二、三步，10 每一步都跑一次。

## 1. 狀態檔

- [x] 1.1 The state file says how the sync process is doing：狀態檔的編碼、權限 0600、先寫暫存檔再改名、讀不懂時當作沒有，以及心跳的年齡與過期（注入現在時間）；做法照 design 的「狀態檔是 owner 檔旁邊的一個 JSON，用鎖來判斷它算不算數」與「心跳 10 秒、超過 60 秒算沒在跑、需要登入時隔 300 秒再試」；以 `swift test --filter SyncStateFileTests` 驗證三個 Example，修正前失敗

## 2. 讀取端

- [x] 2.1 Reader accepts only verified TDLib versions：同步程序持有 TDLib 時檢查狀態檔的版本，其他情況照舊；以 `swift test --filter SyncWriterVersionTests` 驗證 Example 的每一列
- [x] 2.2 Results say how current the sync process is：來源說明多一行 `sync process:`；以 `swift test --filter SyncProcessRoutingTests` 驗證 Example 的每一列
- [x] 2.3 `auth_status` answers from the state file of the sync process：以 `swift test --filter SyncProcessRoutingTests` 驗證 Example 的每一列，並確認沒有開 TDLib
- [x] 2.4 Messages name the sync process as the holder：server 與 `telegram-all` 的訊息都說出同步程序與怎麼結束它；以 `swift test --filter SyncProcessRoutingTests` 驗證

## 3. 主迴圈

- [x] 3.1 The sync process keeps TDLib open：等鎖、心跳、不蓋掉另一個同步程序的狀態檔；照 design 的「主迴圈建立在 TDLibLifecycle 上，不另寫開關與鎖」；以 `swift test --filter SyncProcessTests` 用 fake `TDLibClosable` 驗證三個 Example
- [x] 3.2 The sync process releases TDLib while a login is needed：先關 TDLib 再放鎖，300 秒後才再開；照 design 的「同步程序不自己登入」；以 `swift test --filter SyncProcessTests` 與 `AutoFireSwitchTests` 驗證三個 Example
- [x] 3.3 The sync process ends with TDLib closed：照 design 的「結束時先關 TDLib」；以 `swift test --filter SyncProcessTests` 與 `TerminationSignalsTests` 驗證兩個 Example
- [x] 3.4 依 design 的「user_version 由同步程序在授權完成後讀一次」把 `user_version` 寫進狀態檔；以 `swift test --filter SyncWriterVersionTests` 在測試用的資料庫副本上驗證

## 4. 憑證與指令

- [x] 4.1 API credentials of the sync process：照 design 的「API 憑證是另一個型別」；以 `swift test --filter SyncCredentialsTests` 用 fake 的 Keychain 來源驗證 Example 的每一列
- [x] 4.2 Auto-fire chain covers params, phone, and password steps：關掉 auto-fire 的 client 不看環境變數與 Keychain；以 `swift test --filter AutoFireSwitchTests` 驗證
- [x] 4.3 CLI executable for personal Telegram operations：`sync run` 以外的指令沒有變數時照舊以 64 結束；以 `swift test --filter ProcessExitTests` 驗證
- [x] 4.4 `telegram-all sync run` 接上主迴圈、憑證與訊號，`telegram-all sync --help` 看得到它；以 `swift test --filter SyncCommandTests` 驗證解析（其他三個子命令在 8.1）

## 5. 量測與第一步的文字

- [x] 5.1 把 design 的「量測：只讓 TDLib 開著，新訊息會不會寫進 db.sqlite」填上實際數字，並照結果決定主迴圈要不要主動載入；以內容審閱確認
- [x] 5.2 README、`auth_status` 的工具說明與 CHANGELOG 寫明第一步的行為；以內容審閱確認

## 6. 轉交

- [x] 6.1 Two archive requests are handed to the sync process：socket 0600 放在 0700 目錄、peer uid 檢查、只接受兩種請求、執行前再檢查一次參數、依序執行、長時間的歸檔不中斷、心跳照走；照 design 的「只轉交兩種有型別的請求」；以 `swift test --filter SyncRelayTests` 與 `SyncProcessRelayTests` 用 fake archiver 與暫存目錄裡真的 socket 驗證七個 Example
- [x] 6.2 The sync process archives for the server，連同 Tool routing while TDLib is held by another process、Archive from the local cache 與 Single message media download tool 的改動：server 檢查引數後交給同步程序；沒有被接手時照其他程序持有 TDLib 的做法並說明原因，送出後斷線時回 `sync_process_unavailable`；以 `swift test --filter SyncProcessArchiveToolTests` 驗證兩個 Example 的每一列

## 7. 歸檔 skill

- [x] 7.1 archive-telegram skill configuration and index：Step 3 照 `running` 與 `state` 決定繼續或停止；以 `/bin/bash tests/che-telegram-mcp/test-archive-skill-sync-process.sh` 與內容審閱確認

## 8. launchd 與 release

- [x] 8.1 The sync process runs as a launchd user agent，連同 The sync subcommand 的 `install`、`uninstall`、`status`：plist 由純函式產生、不含秘密；`launchctl` 與路徑都是注入的；測試各個 Example 與 `sync` 的引數表；以 `swift test --filter 'SyncAgentTests|SyncLoginTests|SyncCommandTests'` 驗證
- [x] 8.2 release 管線簽章並發布 `telegram-all`；以 `scripts/release/build-release.sh` 的測試確認產物清單

## 9. 文件

- [x] 9.1 兩份 README、skill 與 CHANGELOG 涵蓋安裝、狀態、移除與轉交；skill 對新行為寫明「0.11.0 之後的 binary」；以內容審閱與 `tests/che-telegram-mcp/` 確認

## 10. 全部測試

- [x] 10.1 第一步結束時 `swift test --package-path che-telegram-all-mcp --skip E2ETests`、`tests/che-telegram-mcp/` 的每個腳本（`/bin/bash`）與 `make check-pins` 全部通過
- [ ] 10.2 最後一步結束時再跑一次同樣的測試，並逐條核對每個 Example 都找得到標記
