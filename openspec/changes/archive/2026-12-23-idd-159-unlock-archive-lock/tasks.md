## 1. 明確放開鎖（測試先寫，先看到失敗）

- [x] 1.1 [P] The archive lock ends with the call（slack-chat-archive）：`ArchiveLockChildProcessTests`（che-slack-mcp）讓子行程握著鎖的 descriptor，涵蓋兩個 Example；`ArchiveLock` 在每個拿到鎖之後的出口先 `LOCK_UN` 再 `close`
- [x] 1.2 [P] The archive lock ends with the call（telegram-chat-archive）：`ArchiveLockChildProcessTests`（che-telegram-all-mcp）涵蓋兩個 Example；`ChatArchiver.archive` 在關閉之前先 `LOCK_UN`

## 2. 文件

- [x] 2.1 [after: 1.1, 1.2] 兩個套件的 CHANGELOG 在 Unreleased 說明不再誤報另一次封存正在執行；以內容審閱驗證
