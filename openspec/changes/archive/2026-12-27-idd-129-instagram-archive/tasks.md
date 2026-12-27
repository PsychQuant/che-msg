## 1. 讀頁面

- [x] 1.1 `PageScriptTests` 涵蓋 Example「pages and what is found」「elements of one screen」，先失敗；以 `swift test --filter PageScriptTests` 驗證
- [x] 1.2 The page is read by structure：`scripts/instagram-page.js` 讓 1.1 通過
- [x] 1.3 `ConversationReaderTests` 涵蓋 Example「120 messages that load 40 at a time」「a conversation that fits on one screen」「a page that ignores scrolling」「waits」，先失敗
- [x] 1.4 The conversation is read from its start to its end：`ConversationReader` 讓 1.3 通過
- [x] 1.5 `SafariPageTests` 與 `ArchiveCommandTests` 涵蓋 Example「arguments of one call」「a failing call」「command lines that stop」，先失敗
- [x] 1.6 Only the confirmed conversation is read：`SafariPage` 與 `ArchiveCommand` 讓 1.5 通過

## 2. 合併、完整性與輸出

- [x] 2.1 `ConversationArchiveTests` 涵蓋 Example「items of two sections」「faults and the reason given」「sections with a gap」「messages in the file」，`TimeMarkerTests` 涵蓋「time markers」，先失敗
- [x] 2.2 Sections are merged without losing or repeating text、A result that is not complete says so、The archive is Markdown that keeps foreign text apart：`ConversationArchive` 與 `TimeMarker` 讓 2.1 通過
- [x] 2.3 `ArchiveCommandTests` 涵蓋 Example「a complete and an incomplete run」，`OutputLocationTests` 涵蓋「output directories」「the written file」，先失敗
- [x] 2.4 The archive stays out of git and of agent instructions：`OutputLocation` 讓 2.3 通過

## 3. Plugin

- [x] 3.1 `tests/che-archive-instagram/test-launcher.sh` 涵蓋 Example「Swift on this Mac」；The tool is built from source：`scripts/instagram-archive.sh` 讓它通過
- [x] 3.2 `tests/che-archive-instagram/test-plugin-layout.sh` 涵蓋 Example「what is checked in the skill」，並以 `test-plugin-layout-mutations.sh` 確認它抓得到錯；The user starts the skill and confirms the conversation：SKILL.md 讓它通過
- [x] 3.3 README、CHANGELOG、marketplace、根目錄 README.md 與 CLAUDE.md 寫明用法、限制與沒有在真實頁面上跑過；以 `claude plugin validate` 與結構測試驗證
