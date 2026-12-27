## 1. 讀頁面

- [x] 1.1 測試涵蓋 Example「what is at the top」「the text of an element」「random elements」「the title bar changes while reading」，先失敗；以 `swift test --filter "CompletenessTests|TextTests"` 驗證
- [x] 1.2 The page is read by structure：`scripts/instagram-page.js` 讓 1.1 通過
- [x] 1.3 `CompletenessTests` 涵蓋「a first part smaller than the screen」「the card comes late」「slow pages」「a message that is late」，先失敗
- [x] 1.4 The conversation is read from its start to its end：`ConversationReader` 讓 1.3 通過，並更新「waits」的次數
- [x] 1.5 `SubprocessTests` 與 `ArchiveCommandTests` 涵蓋「a call that does not end」與全形數字的對話編號，先失敗
- [x] 1.6 Only the confirmed conversation is read：`Subprocess`、`ConversationPage` 與 `ArchiveCommand` 讓 1.5 通過

## 2. 合併、完整性與輸出

- [x] 2.1 `CompletenessTests` 涵蓋「items that look the same」「controls and what only looks like them」「evidence for a seam」「when the height changes」，`SafariPageTests` 涵蓋「a call that hangs on the way」，先失敗
- [x] 2.2 Sections are merged without losing or repeating text、A result that is not complete says so：`ConversationArchive` 讓 2.1 通過
- [x] 2.3 `InertTextTests` 涵蓋「a picture address in a message」「random messages in the file」，先失敗
- [x] 2.4 The archive is Markdown that keeps foreign text apart：`ConversationArchive` 讓 2.3 通過，並更新「messages in the file」
- [x] 2.5 `PublicationTests` 涵蓋「what changes」「a disk inside a work tree」「a file that cannot be written whole」「a directory whose files others may read」，先失敗
- [x] 2.6 The archive stays out of git and of agent instructions：`OutputLocation` 讓 2.5 通過

## 3. 文件

- [x] 3.1 README、SKILL.md 與 CHANGELOG 只寫程式做得到的事；以 `claude plugin validate` 與結構測試驗證
