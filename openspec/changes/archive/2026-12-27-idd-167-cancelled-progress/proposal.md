## Problem

封存工具有兩種情況，每次都在同一個請求被取消的呼叫重複多少次都沒有進展（#167，#155 審查留下的兩點）：

1. 一則訊息提到很多還沒查過的人：名字全部查到才寫入，查到的名字又隨呼叫結束就沒了。提到 20 人、每次在第 12 個請求取消，八次呼叫什麼都沒有寫。
2. lookback 視窗裡的討論串，Slack 的 `latest_reply` 說有新回覆，回覆清單卻是空的：沒有留下紀錄，下一次又問一次。29 個這樣的討論串、每次在第 20 個請求取消，後面討論串裡真的回覆永遠讀不到。

## Root Cause

兩種情況都是呼叫已經做完的工作只存在那一次呼叫裡：名字不能寫進 manifest（規格規定它不放名字），空的回覆也不能當成已讀到的進度（Slack 晚一點才給的回覆會永遠漏掉）。

## Proposed Solution

- server process 的記憶體裡，每個封存留兩樣東西：停下來的那一則訊息已經查到的名字，以及回覆是空的討論串（連同當時的 `latest_reply` 與回覆進度）。不寫進 manifest 或磁碟。
- 只用來省掉停下來的呼叫做過的請求。沒有錯誤、也沒有被限流而結束的呼叫會把兩樣都清掉，名字在那一則寫入後也清掉，所以正常完成的呼叫之後照舊重新查。
- 有上限：20 個封存、每個 5000 個名字與 10000 個討論串。工作區移除後，下一次讀工作區清單時清掉。

## Non-Goals

- 不寫入磁碟，server 重新啟動就從頭來。
- 空的回覆不移動回覆進度。代價（Slack 晚給、而每次呼叫都失敗到訊息離開視窗）寫在規格裡，連同接受的理由。
- 不改取消後的錯誤文字。

## Success Criteria

- 兩個重現都有測試，修改前失敗、修改後通過；`swift test --package-path che-slack-mcp` 全部通過。

## Impact

- Affected specs: slack-chat-archive（新增「Work remembered between calls」，修改「Thread replies and lookback」與「Archive concurrency and partial progress」）
- Affected code:
  - New: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveMemory.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveMemoryTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveMemoryTestSupport.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveRememberedNamesTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveEmptyThreadTests.swift
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/DirectMessageNames.swift, che-slack-mcp/Sources/CheSlackMCPCore/SlackToolHandler.swift, che-slack-mcp/Sources/CheSlackMCPCore/WorkspaceSelection.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveCancelledPageTests.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
