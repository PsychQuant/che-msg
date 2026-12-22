## 1. 測試（先寫、先失敗）

- [x] 1.1 「Names of content types that depend on the stored record」：`LocalReaderStoredRecordTypeTests` 以合成紀錄對 12 種類型測每一條分支、三個版本界線的兩側、每一種在需要的欄位之前斷掉、每一種帶未定義的位元；以 `swift test --package-path che-telegram-all-mcp --filter LocalReaderStoredRecordTypeTests` 驗證
- [x] 1.2 `PaidMessagesPrice` 經快取資料庫：頻道、超級群組、私人聊天、沒有紀錄的頻道；同一個聊天只查一次；以同一個指令驗證
- [x] 1.3 「Reader answers five tools with the TDLib-mode JSON fields」：每一個內部類型的測試改寫成「紀錄在類型之後結束」；以 `swift test --package-path che-telegram-all-mcp --filter LocalReaderContentTypeTests` 驗證
- [x] 1.4 「Markdown output format」：快取裡的聯絡人、骰子與隱藏的主題分別寫成 `[contact]`、`[dice]`、`[other]`；快取重跑不改既有的 `[other]` 區塊；以同上兩個指令驗證

## 2. 實作

- [x] 2.1 `TDLibContentTypeNames` 加第二個函式，只讀表裡的欄位；`TDLibMessageDecoder` 先設 `kind` 再呼叫它；1.1 通過
- [x] 2.2 `TDLibCacheDatabase` 提供聊天是不是廣播頻道，需要時才查、每個聊天記住結果，查詢錯誤照樣往外丟；1.2 通過

## 3. 文件

- [x] 3.1 README 的「Several sessions」「Message objects」與 dump 段落、CHANGELOG 條目、原始碼裡列出 12 種的說明；以內容審閱確認
- [x] 3.2 `swift test --package-path che-telegram-all-mcp --skip E2ETests` 全部通過
