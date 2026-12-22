## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Archive request budget」與「Archive call that cannot move forward」：`ArchiveBudgetTests` 斷言 250 個討論串在 1000、256、1 個請求內寫完、預算 1、2、3、7 在四種狀況下重複呼叫都會結束、姓名超出預算照查、`no_progress` 的結果；以 `swift test --package-path che-slack-mcp --filter ArchiveBudgetTests` 驗證
- [x] 1.2 「Thread replies and lookback」：`ArchiveBudgetTests` 斷言預算在回顧窗口內用完時保存已讀討論串的書籤，下一次接著讀其他的；以 1.1 的指令驗證
- [x] 1.3 「Incremental archive and manifest」與「Archive concurrency and partial progress」：`ArchiveSavedProgressTests` 斷言四種錯誤之後從第一頁底下繼續、讀第三頁時 manifest 已記到第二頁、回覆失敗時寫入前面的訊息、另一個下界的範圍不被蓋掉，並以 40 個固定種子的隨機對話斷言沒有訊息遺失或重複；以 `swift test --package-path che-slack-mcp --filter ArchiveSavedProgressTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1, 1.2] 「Archive request budget」：歷史頁、回覆頁與姓名查詢合計數到 1000 就停，每一次被停下的呼叫都有進展；以 1.1 的測試與既有的歸檔測試（`--filter Archive`）驗證
- [x] 2.2 [after: 1.3] 「Archive concurrency and partial progress」：每合併一頁或一個續讀的討論串就寫 manifest，其他錯誤的結果說明保留了什麼；以 1.3 的測試驗證
- [x] 2.3 [after: 1.1] 「Archive call that cannot move forward」：沒有任何進展又未完成的呼叫回 `no_progress`；以 1.1 的測試驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2, 2.3] 工具說明、README 與 CHANGELOG 的 Unreleased 說明預算、`stopped_reason` 的三個值與錯誤之後的接續；以內容審閱確認
