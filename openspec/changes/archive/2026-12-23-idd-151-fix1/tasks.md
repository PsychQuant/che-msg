## 1. 測試（先寫，修改前失敗）

- [x] 1.1 「archive-telegram end-of-run check and report」：`tests/che-telegram-mcp/test-archive-skill-git-warning.sh` 用真的 git 核對 Example「which git warnings are reported」的四種配置，並斷言 SKILL.md 的 Step 2、Step 4、Step 7 寫著這條規則；以在修改前的 SKILL.md 上執行、看到後三項失敗驗證

## 2. 修正

- [x] 2.1 [after: 1.1] 「archive-telegram end-of-run check and report」：SKILL.md 只在工具指出的工作樹就是 Step 2 探測過的那一個時不回報 `warning`，其他情形在 Step 7 回報；以 1.1 的測試驗證
- [x] 2.2 [after: 2.1] plugin 的 README 與 CHANGELOG 照新行為改寫；以內容審閱與 `tests/che-telegram-mcp/*.sh` 驗證
