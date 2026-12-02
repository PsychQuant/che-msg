## 1. 路徑檢查擴充

- [x] 1.1 受保護目錄加入四個瀏覽器目錄，`~/.config/gh` 擴大為整個 `~/.config`。驗證：測試 Example「Browser data directories are refused」「Any tool's settings under the config directory are refused」，帶 `spec-example: telegram-file-sending / <Example title>` 標記，先看到失敗再實作，`swift test` 通過。（Requirement: Paths are checked before anything is sent）
- [x] 1.2 受保護檔案（`~/.netrc`、`~/.git-credentials`、`~/.npmrc`、`~/.pypirc`）以路徑或裝置與 inode 比對，回新原因 `protected file`。驗證：測試 Example「A credential file in the home directory is refused」，帶標記，`swift test` 通過。（Requirement: Paths are checked before anything is sent）[after: 1.1]
- [ ] 1.3 `.env` 檔名規則：給定路徑或解開 symlink 後的檔名是 `.env` 或以 `.env.` 開頭（不分大小寫）即拒絕，原因 `protected file`。驗證：測試 Example「An env file anywhere is refused」，帶標記，`swift test` 通過。（Requirement: Paths are checked before anything is sent）[after: 1.2]

## 2. 描述與文件

- [ ] 2.1 兩支工具的描述寫出受保護的憑證檔與 `.env`，CHANGELOG 的 Unreleased 條目改列新的清單。驗證：`swift test` 通過（工具定義測試仍檢查「cannot be recalled」），內容審閱 CHANGELOG 與描述一致。（Requirement: Paths are checked before anything is sent）[after: 1.3]
