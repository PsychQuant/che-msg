## 1. 版本判斷（測試先寫，先看到失敗）

- [x] 1.1 An installed binary at least as new as the pin is kept：`tests/che-slack-mcp/test-wrapper-version-decision.sh` 涵蓋三個 Example，另測相同版本、較舊版本、兩位數的次版號與只有紀錄沒有 binary；wrapper 改用 `version_at_least`

## 2. 文件

- [x] 2.1 [after: 1.1] README 的「How the wrapper works」與 plugin 的 CHANGELOG 說明較新的 binary 會留著、舊 session 要重新啟動；以內容審閱與 `test-plugin-layout.sh` 驗證
