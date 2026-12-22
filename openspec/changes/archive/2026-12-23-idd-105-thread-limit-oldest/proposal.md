## Why

`get_thread_replies` 沒有 `limit` 與 `oldest`：一次最多回傳約 1,000 則回覆（5 頁，每頁 200 則），再往後的回覆沒有任何參數讀得到，`has_more` 說還有也沒用。結果太長時，MCP 用戶端會截斷或另存成檔案，模型也沒有更小的請求可以改用。呼叫者自己猜著傳 `limit` 或 `oldest` 時，工具安靜地忽略它們。

## What Changes

- 新增選用的 `limit`（1 到 200，預設 200）：只算回覆，不算串頭。
- 新增選用的 `oldest`：只回傳這個時間戳之後的回覆，不再附上串頭。上一次最後一則回覆的 `ts` 就是下一次的 `oldest`，所以任何長度的串都能一段一段讀完。
- `has_more` 在 Slack 說還有，或為了符合 `limit` 而截掉回覆時為 true。
- 不帶這兩個參數的呼叫改為最多 200 則回覆（原本約 1,000 則）。
- 向 Slack 要 `limit` 加一則，因為文件沒有說串頭算不算在 Slack 的 `limit` 裡；Slack 回得比要的少又給了 cursor 時才讀下一頁，最多 5 頁。

## Non-Goals

- 歸檔工具讀串的方式不變。
- `ToolArguments` 照舊忽略工具沒有定義的參數。

## Impact

- Affected specs: slack-mcp-tools
- Affected code:
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ReadTools.swift, che-slack-mcp/Sources/CheSlackMCPCore/ReadToolSchemas.swift, che-slack-mcp/Sources/SlackWebLib/SlackReadMethods.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md, che-slack-mcp/Tests/CheSlackMCPCoreTests/ThreadRepliesToolTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ReadArgumentTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/WorkspaceToolsTests.swift
  - New: che-slack-mcp/Tests/CheSlackMCPCoreTests/ThreadPagingTests.swift
  - Removed: (none)
