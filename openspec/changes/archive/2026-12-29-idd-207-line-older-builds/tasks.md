## 1. 啟動程式

- [x] 1.1 A build outside the install directory is started and never replaced：先寫測試再改；以 `tests/che-line-mcp/test-wrapper-version-decision.sh` 與 `test-wrapper.sh` 驗證
- [x] 1.2 Nothing is started on a macOS older than 15，A chosen binary wins and nothing is downloaded 也受它限制；以 `tests/che-line-mcp/test-wrapper.sh` 驗證
- [x] 1.3 Something other than a file in the binary's place is named as the reason；以 `tests/che-line-mcp/test-wrapper.sh` 驗證
- [x] 1.4 The wrapper answers the first request when it does not start the server：沒有 `jq` 1.7 以上時 id 為 null；以 `tests/che-line-mcp/test-wrapper.sh` 驗證

## 2. 說明

- [x] 2.1 外掛 README 寫明何時不下載、從 0.6.0-dev 升級、更新與移除，CHANGELOG 的 0.7.0 同步；以 `tests/che-line-mcp/test-plugin-layout.sh` 驗證
