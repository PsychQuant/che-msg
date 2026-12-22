## Problem

`che-slack-mcp` 的用戶端有五個問題，都在 `main` 上離線重現過：

1. 並行名額用完時，排隊中的呼叫被取消後仍留在隊伍裡，要等別的請求結束才離開。
2. 那個已取消的呼叫輪到名額後仍會送出請求；`send_message` 會因此貼出呼叫者已經取消的訊息。
3. `Retry-After` 沒有上限：`86400` 會讓一次工具呼叫等一天，接近 `Int.max` 的值會讓 `Task.sleep` 直接結束整個程序。
4. 大到 `Int` 裝不下的 `Retry-After` 被當成 1 秒，最長的等待變成最短的。
5. 請求進行中被取消時，`URLSession` 丟的是 `URLError.cancelled`，被回報成網路錯誤。

## Root Cause

- `SlackPacer.takeSlot` 用沒有取消處理的 `withCheckedContinuation` 等名額；`waitForStart` 不需要睡眠時不檢查取消。
- `SlackWebClient.call` 直接睡 `Retry-After` 的秒數；`retryAfterSeconds` 把 `Int(value)` 失敗一律當成沒有這個標頭。
- `attempt` 只把型別是 `CancellationError` 的錯誤當成取消。

## Proposed Solution

- 隊伍裡存 id 與會丟錯的 continuation，取消時由 actor 移出並立刻結束；從隊伍移出的人負責 resume，所以只會 resume 一次。記錄開始時間之前先檢查取消。
- 最長只等 300 秒；超過就立刻丟 `rateLimited`，不睡、不重試，帶著 Slack 給的秒數。純數字但超出 `Int` 的值算超過上限。
- 任務已取消時丟出的錯誤一律是取消；`chat.postMessage` 另外分辨請求是否已經送出，讓 `send_message` 保留「訊息可能已貼出」的提示。

## Non-Goals

- 不限制一次呼叫的總等待時間：最多仍可能等 3 次 300 秒。每次歸檔的預算是 #104 的事。
- `plugins/` 不改；README 的對應說明等釘選新 binary 的版本再改。

## Success Criteria

- `swift test --package-path che-slack-mcp` 全部通過，其中新測試在修改前會失敗。
- `spec-change.py links` 對這個分支回 `ok`。

## Impact

- Affected specs: slack-web-client, slack-mcp-tools
- Affected code:
  - Modified: che-slack-mcp/Sources/SlackWebLib/SlackPacing.swift, che-slack-mcp/Sources/SlackWebLib/SlackWebClient.swift, che-slack-mcp/Sources/SlackWebLib/SlackError.swift, che-slack-mcp/Sources/SlackWebLib/SlackWriteMethods.swift, che-slack-mcp/Sources/CheSlackMCPCore/SendMessageTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/ToolText.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - New: che-slack-mcp/Tests/SlackWebLibTests/CallCancellationTests.swift
  - Removed: (none)
