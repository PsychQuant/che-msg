## 1. Client

- [x] 1.1 File listing 與 Kinds of files：`FileListTests` 涵蓋 Example「what makes a kind」「pages and what is asked for next」；實作前失敗
- [x] 1.2 File downloads：`FileDownloadTests` 涵蓋 Example「which addresses get the credential」，`FileStreamTransportTests` 涵蓋「nothing is sent to the other address」；實作前失敗

## 2. 工具

- [x] 2.1 Listing files 與 Direct messages in a file list：`ListFilesToolTests` 涵蓋三個 Example；實作前失敗
- [x] 2.2 Names of saved files：`SavedFileNameTests`；實作前失敗
- [x] 2.3 Saving files 與 Where files are saved：`SaveFilesToolTests`、`SaveFilesLocationTests`；實作前失敗
- [x] 2.4 Saving again：`SaveFilesAgainTests`；實作前失敗
- [x] 2.5 Downloads that are not the file：`SaveFilesFailureTests`；實作前失敗
- [x] 2.6 Message text is marked as data：`MessageNoticeTests` 加上兩個工具

## 3. 文件

- [x] 3.1 README、CHANGELOG、plugin 說明與工具比較表寫明兩個工具，以及需要 0.12.0 之後的 binary；以 `tests/che-slack-mcp/*.sh` 驗證
