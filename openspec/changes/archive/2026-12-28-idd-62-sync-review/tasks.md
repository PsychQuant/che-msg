## 1. 放開 TDLib 與狀態檔

- [x] 1.1 The sync process ends with TDLib closed、The sync process releases TDLib while a login is needed：`SyncProcessTests` 與 `SyncProcessRelayTests` 涵蓋 Example「a close that hangs while a login is needed」「a request that does not end when it is cancelled」「an archive that ends in time and one that does not」；修正前失敗
- [x] 1.2 The state file says how the sync process is doing、The sync process keeps TDLib open 與 `auth_status` answers from the state file of the sync process：`SyncProcessTests`、`SyncStateFileTests` 與 `SyncProcessRoutingTests` 涵蓋 Example「another one takes the lock during the login wait」「two tries before the lock is free」「the age of a heartbeat」「answers by state」；修正前失敗，最後一項除外（只換掉已經不存在的狀態）
- [x] 1.3 照設計「放開 TDLib 的順序」與「狀態檔只由持有鎖的程序寫」實作，1.1 與 1.2 通過

## 2. 請求

- [x] 2.1 Two archive requests are handed to the sync process：`SyncProcessRelayTests` 與 `SyncRelayTests` 涵蓋 Example「TDLib that closes for 3 seconds」「a link made while the request waits」「a file named like the socket」「permissions, links and long paths」；修正前失敗
- [x] 2.2 A cancelled archive writes no further file：`ArchiveCancellationTests` 涵蓋 Example「cancelled before a day file and before a media file」；修正前失敗

## 3. 安裝

- [x] 3.1 The sync process runs as a launchd user agent：`SyncAgentTests` 涵蓋 Example「what is there afterwards」「one that was changed」「one that appears while the agent ends」「a status that is neither 0 nor 113」「who holds TDLib and whether launchd runs the agent」；修正前失敗
- [x] 3.2 The agent is installed only when it can work：`SyncAgentTests` 與 `SyncLoginTests` 涵蓋 Example「when install refuses」「parameters that hang and parameters that are refused」；修正前失敗

## 4. 文字

- [x] 4.1 archive-telegram skill configuration and index：`tests/che-telegram-mcp/test-archive-skill-sync-process.sh` 涵蓋 Example「with and without the line of the sync process」；修正前失敗
- [x] 4.2 兩份 README 與兩份 CHANGELOG 寫明新的行為，以及指令列登入需要的環境變數；以內容審閱確認
