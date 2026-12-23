## 1. 結果的保存與等待（測試先看到失敗）

- [x] 1.1 第一個結果留下，更新處理返回時已經記錄（#141、#146）；以 `SendResultOrderTests` 的 `testADeletionAfterAFailureDoesNotReplaceIt` 與 `testTheUpdateStepHasRecordedTheResultWhenItReturns` 驗證
- [x] 1.2 [after: 1.1] 逾時一步決定全部檔案（#142）；以 `testAResultRecordedAfterTheDeadlineIsNotUsed` 驗證
- [x] 1.3 [after: 1.1] 同一則訊息的每個等待都拿到結果（#143）；以 `testOneKeyWaitedForTwice` 驗證
- [x] 1.4 [after: 1.1] 傳送進行中不丟掉超過一小時的結果，`sendFiles` 從第一次送出到讀完結果都算進行中（#144）；以 `testResultsOlderThanAnHourDuringASend` 驗證
- [x] 1.5 失敗的更新不需要新的訊息 id（#145）；以 `SendResultWaiterTests` 的 `testSendResultUpdateJSONIsReadByTheSendResultReader` 新增的三列驗證

## 2. 文件

- [x] 2.1 [after: 1.5] CHANGELOG 記下六個修正與 `SendResultWaiter` 不再是 actor；以內容審閱驗證
