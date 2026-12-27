## 1. 結束行程

- [x] 1.1 The server ends without running exit functions 與 A command ends without running exit functions：`ProcessExitTests` 涵蓋 Example「how the server ends」與「how a command ends」的每一列，並以 `--version` 確認探針會回報一般的結束；以 `swift test --filter ProcessExitTests` 驗證，修正前失敗
- [x] 1.2 `ProcessExit.leave` 清空輸出的緩衝後以 `_exit` 結束，server 的 `main.swift` 與 `telegram-all` 的 `main()` 使用它；1.1 通過

## 2. 文字

- [x] 2.1 CHANGELOG 寫明改了什麼，以及這是從當機報告與原始碼推論、沒有量測；以內容審閱確認

## 3. 全部測試

- [x] 3.1 `swift test --skip E2ETests`、`tests/che-telegram-mcp/` 的測試與 `make check-pins` 全部通過
