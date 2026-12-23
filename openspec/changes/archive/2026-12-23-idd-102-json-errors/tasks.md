## 1. 一個寫 JSON 的地方（測試先看到失敗）

- [x] 1.1 `JSONOutput` 先檢查再寫，寫不出來就丟錯誤，已經做了事的呼叫另有說法；以 `JSONRefusalTests` 的 `testValuesJSONCannotHoldAreRefused` 與 `testCallsThatChangedSomethingSaySo` 驗證
- [x] 1.2 [after: 1.1] 其他八個地方改用它，備援文字不變；以 `testNoOtherFileWritesJSONDirectly` 驗證
- [x] 1.3 匯出讀不到訊息列表時停下、不寫檔；以 `testADumpStopsWhenTheHistoryIsNotAList` 驗證

## 2. 文件

- [x] 2.1 [after: 1.3] CHANGELOG；以內容審閱驗證
