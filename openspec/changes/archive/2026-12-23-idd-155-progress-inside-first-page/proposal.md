## Problem

#104 與 #108 的審查留下兩個情況，重複呼叫封存工具沒有進展（#155）：

1. 呼叫在第一頁歷史裡被取消時，什麼都沒有留下。200 個討論串、每次在第 191 個請求取消，每次都從頭送同樣的 191 個請求，永遠不會有檔案。
2. lookback 視窗裡的討論串沒有帶回新回覆時，請求預算不會讓呼叫停下。

## Root Cause

第 1 點：一頁的發文者名字等到寫入那一頁時才查，而取消之後不能再送請求（#108），所以讀到的訊息因為沒有名字而整批丟掉。lookback 視窗與接續的討論串還多一個原因：中途停下時不記錄已寫入的回覆進度（#104），下一次又讀同樣的討論串。

第 2 點：只有寫入訊息或移動討論串的紀錄才算進展，沒有進展時預算不停止呼叫。

## Proposed Solution

- 訊息一讀到就查它需要的名字，討論串的回覆也一樣，所以寫入時不需要請求。
- 中途停下時，照樣寫入並記錄停下之前讀到的訊息與回覆；討論串停在中間時記為未讀完。
- 日檔與 manifest 的格式不變。取消之後仍然不送任何請求。

## Non-Goals

- 第 2 點不改。每次呼叫最多 50 頁、每頁 200 則，仍有上限；而它的前提（Slack 留著過期的 `latest_reply`）沒有查證過。唯一便宜的做法是把 `latest_reply` 當成已讀到的進度，如果 Slack 的回覆清單只是晚一點更新，那則回覆就永遠漏掉。
- 沒有名字的訊息不先寫入再補：日檔的區塊寫入後不再改。

## Success Criteria

- `swift test --package-path che-slack-mcp` 通過，三個新的 Example 都有對應的測試。

## Impact

- Affected code:
  - New: che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveCancelledPageTests.swift
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveBudget.swift, che-slack-mcp/Sources/CheSlackMCPCore/DirectMessageNames.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
- Affected specs: slack-chat-archive
