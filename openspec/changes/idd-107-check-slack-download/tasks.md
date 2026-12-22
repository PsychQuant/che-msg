## 1. 下載函式庫

- [x] 1.1 `lib/download.sh` 的 staging 目錄、訊息前綴、README 指引與等待變數由 `DOWNLOAD_PLUGIN` 決定，兩支 Telegram wrapper 在 source 之前設定它；以 `tests/che-telegram-mcp/` 全部通過（測試不改）驗證
- [x] 1.2 Both plugins carry the same download library：che-slack-mcp 有 `lib/download.sh` 與 `lib/startup-error.sh` 的副本；`test-plugin-layout.sh` 比對兩份，`test-plugin-layout-mutations.sh` 改動一份並確認失敗（標記 `slack-plugin-install / One copy is changed / one line added to the Slack copy`）[after: 1.1]

## 2. Slack wrapper（測試先寫，先看到失敗）

- [x] 2.1 [after: 1.2] Only an asset that matches the pinned sha256 is installed：`test-wrapper-checksum.sh` 涵蓋四個 Example；wrapper 釘住 0.10.0 的 sha256 並下載固定網址
- [x] 2.2 [after: 1.2] A download never holds up or blocks a start：`test-wrapper-download.sh` 涵蓋五個 Example；下載改在背景進行，拿掉 `mkdir` 鎖
- [x] 2.3 [after: 2.2] Leftovers of earlier wrappers are removed only when they are safe to remove：`test-wrapper-download.sh` 涵蓋兩個 Example；wrapper 在啟動時清掉超過一小時的舊鎖與暫存檔
- [x] 2.4 [after: 1.2] The wrapper answers the first request when it does not start the server：`test-wrapper.sh` 涵蓋兩個 Example；wrapper 用 `read_first_request` 回答
- [x] 2.5 [after: 2.1] `test-plugin-layout.sh` 檢查 `lib/` 的內容與 pin 是否屬於 `DESIRED_VERSION`，變異測試各有一例

## 3. 發布工具

- [ ] 3.1 [after: 2.1] Release checks cover the Slack plugin's pin：`test-check-versions.sh` 涵蓋兩個 Example，`test-build-release.sh` 的 Slack 案例改成 build 前只看 binary 的位置；`check-versions.sh` 照做；以 `make test-release` 與 `make check-pins` 驗證

## 4. 文件

- [ ] 4.1 [after: 3.1] README 的「How the wrapper works」「When slack does not start」「Manual install」、兩個 plugin 的 CHANGELOG、`RELEASING.md`、`Makefile`、`CLAUDE.md` 照新行為改寫；以內容審閱與 `test-plugin-layout.sh` 驗證
