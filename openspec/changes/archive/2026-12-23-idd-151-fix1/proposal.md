## Problem

第 1 輪審查（PsychQuant/che-msg#151）指出 `archive-telegram` skill 會丟掉唯一的提示。工具對寫進 git 工作樹的歸檔給 `warning`，skill 說 Step 2 已經確認 git 會忽略它，所以不必回報。但 Step 2 只看 `output_dir` 所在的 repo：

- `output_dir` 不在任何 repo 裡時，Step 2 略過探測；`<chat_id>/` 是連到別的 repo 的 symlink，或它自己裡面有 `.git` 時，檔案仍然落在一個工作樹裡。
- `output_dir` 被自己的 repo 忽略、`<chat_id>/` 裡另有 `.git` 時，探測會過，檔案卻在另一個工作樹裡。

這兩種情形下，別人的訊息可能被 commit，而使用者看不到任何提示。

## Root Cause

「Step 2 已經確認」只在工具指出的工作樹就是 Step 2 探測的那一個時成立，skill 沒有寫這個條件。

## Proposed Solution

skill 記下 Step 2 印出的最上層路徑。`warning` 指出的工作樹和它完全相同、而且探測過，才不回報；其他情形都在該聊天的報告裡寫出工作樹的路徑，說明沒有確認 git 會忽略那些檔案。核對與書籤不受影響。

## Non-Goals

- 工具不改：`warning` 已經指出正確的工作樹。
- skill 不替另一個 repo 跑 `check-ignore`，也不在歸檔前先找每個聊天目錄的 repo。所以在另一個 repo 裡已經忽略的歸檔也會回報。

## Success Criteria

- `tests/che-telegram-mcp/test-archive-skill-git-warning.sh` 在修改前的 SKILL.md 上失敗，修改後通過。它用真的 git 核對四種配置，但對 skill 只讀文字，不能證明 Claude 會照做。

## Impact

- Affected specs: telegram-chat-archive（修改「archive-telegram end-of-run check and report」）
- Affected code:
  - Modified: plugins/che-telegram-mcp/skills/archive-telegram/SKILL.md, plugins/che-telegram-mcp/README.md, plugins/che-telegram-mcp/CHANGELOG.md
  - New: tests/che-telegram-mcp/test-archive-skill-git-warning.sh
  - Removed: (none)
