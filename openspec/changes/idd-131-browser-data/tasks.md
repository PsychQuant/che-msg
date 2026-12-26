## 1. 受保護目錄

- [ ] 1.1 `SendFileCheckTests` 涵蓋 Example「Safari's container and the other listed browsers are refused」，帶 `spectra-scenario` 標記，修正前失敗；以 `swift test --filter SendFileCheckTests` 驗證
- [ ] 1.2 Paths are checked before anything is sent：`SendFileCheck.protectedHomeDirectories` 加入七個目錄；1.1 通過

## 2. 文件

- [ ] 2.1 CHANGELOG 的 Unreleased 條目列出七個目錄；以內容審閱確認，全套離線測試通過
