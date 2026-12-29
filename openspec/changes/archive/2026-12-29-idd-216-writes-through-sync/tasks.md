## 1. 呼叫的型別

- [x] 1.1 封閉的具名呼叫，不傳工具名稱與任意參數：`TelegramCallTests` 涵蓋 18 個 case 的編碼、檢查與執行；`TelegramCallArgumentsTests` 涵蓋每個工具的參數；實作前無法編譯

## 2. 同步程序

- [x] 2.1 Requests are handed to the sync process（原名 Two archive requests are handed to the sync process）：`SyncRelayCallTests` 涵蓋 Example「two sends beside an archive」「a call and an archive whose clients are cancelled」「what the socket refuses」；照設計「呼叫不排在歸檔後面」與「client 離開時取消呼叫」實作；單一路線時前兩個失敗
- [x] 2.2 The sync process ends with TDLib closed：`SyncProcessRelayTests` 涵蓋 Example「a send that ends in time and one that does not end」；照設計「呼叫不擋住鎖」實作；修正前鎖沒有放開

## 3. MCP server

- [x] 3.1 Calls handed to the sync process：`SyncProcessCallToolTests` 涵蓋 Example「each tool with its answers and errors」「where it can break」「a write and a read」「an unknown chat and a closed TDLib」；照設計「沒有回答時不說可以重做」實作；修正前失敗
- [x] 3.2 Tool routing while TDLib is held by another process：`SyncProcessArchiveToolTests` 的 `testOnlyToolsThatNeedNothingButTDLibAreHandedOver` 涵蓋「routing table」的同步程序那一欄；修正前失敗
- [x] 3.3 Answers from TDLib state when TDLib is not synced：`SyncProcessCallToolTests` 涵蓋 Example「which tools carry the note」；修正前失敗
- [x] 3.4 Paths are checked before anything is sent、File sending follows the client's existing chat and lifecycle rules：`SyncProcessCallToolTests` 涵蓋 Example「refused by the server and by the sync process」；修正前失敗
- [x] 3.5 Messages name the sync process as the holder：`SyncProcessRoutingTests` 的 `testMessagesNameTheSyncProcess` 改用有效的參數，仍然通過

## 4. 說明

- [x] 4.1 兩份 README、兩份 CHANGELOG、`send` 與 `telegram-messaging` skill 說明哪些工具交給同步程序、沒有回答時怎麼做、誰能用 socket
