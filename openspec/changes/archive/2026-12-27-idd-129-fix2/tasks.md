## 1. 讀頁面

- [x] 1.1 `CompletenessTests` 涵蓋 Example「what is at the top」「something above the card」，`TextTests` 涵蓋「the text of an element」「an element without a box」「what is not visible」「a picture of an emoji」「random elements」，先失敗；以 `swift test` 驗證
- [x] 1.2 The page is read by structure：`scripts/instagram-page.js` 讓 1.1 通過

## 2. 完整與否

- [x] 2.1 `CompletenessTests` 涵蓋「a top that never settles」「places of the readings」「a height that only a scroll reports」，並更新「evidence for a seam」，先失敗
- [x] 2.2 The conversation is read from its start to its end、A result that is not complete says so：`ConversationReader` 與 `ConversationArchive` 讓 2.1 通過

## 3. 輸出

- [x] 3.1 `OutputLocationTests` 涵蓋「what git answers」「not a directory」「the mode of the file」「at the last moment」，先失敗
- [x] 3.2 The archive stays out of git and of agent instructions：`OutputLocation` 讓 3.1 通過

## 4. 文件

- [x] 4.1 README、SKILL.md 與 CHANGELOG 只寫程式做得到的事；以 `claude plugin validate` 與結構測試驗證
