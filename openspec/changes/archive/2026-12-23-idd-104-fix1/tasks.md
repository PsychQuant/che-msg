## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「Archive request budget」：`ArchiveBudgetTests.mentionsAreBounded` 斷言 3500 個提及的訊息用 2000 個請求寫完，`sendersBeforeMentions` 斷言提及不會讓後面的寄件人失去姓名；以 `swift test --package-path che-slack-mcp --filter ArchiveBudgetTests` 驗證
- [x] 1.2 「Incremental archive and manifest」：`ArchiveBudgetTests.rangeWithCutThreadsEnds` 斷言長短不一的討論串在 4 次與 3 次呼叫內讀完，`randomRangesEnd` 以 30 個固定種子斷言呼叫會結束、沒有兩次留下同樣的 manifest；以 1.1 的指令驗證
- [x] 1.3 「Archive concurrency and partial progress」：`ArchiveSavedProgressTests.fileErrorOnSecondPage`、`manifestCannotBeWritten` 與 `errorInsideWindow` 斷言檔案錯誤與窗口內的錯誤說明保留了什麼；以 `swift test --package-path che-slack-mcp --filter ArchiveSavedProgressTests` 驗證

## 2. 實作

- [x] 2.1 [after: 1.1] 「Archive request budget」：寄件人先查，提及的人查到預算加 1000 個請求為止；以 1.1 的測試驗證
- [x] 2.2 [after: 1.2] 「Incremental archive and manifest」：有被切斷的討論串時保留或建立範圍紀錄；以 1.2 的測試與既有的 `ArchiveRangeTests` 驗證
- [x] 2.3 [after: 1.3] 「Archive concurrency and partial progress」：檔案錯誤也說明保留了什麼；以 1.3 的測試驗證

## 3. 文件

- [x] 3.1 [after: 2.1, 2.2, 2.3] 工具說明、README 與 CHANGELOG 寫出實際的上限與錯誤時不移動的紀錄；以內容審閱確認
