## 1. 選擇要啟動的執行檔

- [x] 1.1 先寫 `tests/che-line-mcp/lib/line_wrapper_harness.sh` 與 `tests/che-line-mcp/test-wrapper.sh`，涵蓋 The server is started with exports only、A chosen binary wins and nothing is downloaded、Binaries outside the install directory are used as they are、The wrapper answers the first request when it does not start the server；以舊的 wrapper 執行會失敗
- [x] 1.2 改寫 `plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh`，依規格的順序選擇執行檔，固定以 `--exports` 啟動；以 `bash tests/che-line-mcp/test-wrapper.sh` 驗證

## 2. 下載與核對

- [x] 2.1 先寫 `test-wrapper-checksum.sh`、`test-wrapper-download.sh`、`test-wrapper-version-decision.sh`；以舊的 wrapper 執行會失敗
- [x] 2.2 Only an asset that matches the pinned sha256 is installed：wrapper 有 `DESIRED_VERSION`、`SHA256_PIN_VERSION`、`SHA256_PIN` 三行，後兩行留空到發行時填入；以 `bash tests/che-line-mcp/test-wrapper-checksum.sh` 驗證
- [x] 2.3 A download never holds up or blocks a start、An unwritable install directory is named as the reason：以 `bash tests/che-line-mcp/test-wrapper-download.sh` 驗證
- [x] 2.4 An installed binary at least as new as the pin is kept：以 `bash tests/che-line-mcp/test-wrapper-version-decision.sh` 驗證
- [x] 2.5 The plugin carries the shared download library：`lib/` 與 che-telegram-mcp 的逐位元組相同；以 `test-plugin-layout.sh` 與 `test-plugin-layout-mutations.sh` 驗證

## 3. 外掛資料與文件

- [x] 3.1 外掛版本改為 0.7.0，`plugin.json` 與 `marketplace.json` 一致，新增 CHANGELOG；以 `test-plugin-layout.sh` 與 `claude plugin validate` 驗證
- [x] 3.2 Register the local che-msg plugin：`test_plugin.py` 以獨立的 HOME 啟動，不碰使用者的 `~/bin`；以 `python3 tests/che-line-mcp/test_plugin.py` 驗證
- [x] 3.3 外掛與伺服器的 README 寫明安裝、權限設定、啟動順序與手動安裝，拿掉不再正確的敘述；以搜尋與內容審閱確認
