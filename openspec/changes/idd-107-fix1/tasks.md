## 1. 行為（測試先寫，先看到失敗）

- [x] 1.1 A `~/bin` that cannot be written is named as the reason：`tests/che-slack-mcp/test-wrapper-download.sh` 案例 11 涵蓋兩個 Example；`download_stage` 回報狀態 41
- [x] 1.2 The wait variable is read in every locale：同一支測試的案例 12，以及 `tests/che-telegram-mcp/test-wrapper-background-download.sh` 案例 6；變數名稱以 `LC_ALL=C tr` 計算
- [x] 1.3 [after: 1.1, 1.2] 兩份 `lib/download.sh` 逐位元組相同，以 `tests/che-slack-mcp/test-plugin-layout.sh` 驗證

## 2. 文件

- [x] 2.1 Slack plugin 的 README（隔離屬性、jq 與 macOS 版本、原因寫在哪裡）、兩個 plugin 的 CHANGELOG、`RELEASING.md` 第 8 步的 README 版本文字；以內容審閱與 plugin 的結構測試驗證
