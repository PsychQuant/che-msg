## Problem

`archive_conversation_to_markdown` 有三個問題，都在 `main` 上離線重現過：

1. 一次呼叫只限制歷史頁數。每個討論串最多 5 個請求、每個不同的寄件人或被提及的人一個 `users.info`，都沒有上限，一次呼叫可能跑上好幾個小時。
2. 除了限流以外，任何錯誤都會丟掉進度：第一頁已寫進日檔，第二頁網路錯誤，manifest 沒有寫，下一次從最新的訊息重讀。
3. Slack 回 `has_more: true` 卻不給游標也不給訊息時，每次呼叫都回同樣的 `complete: false`，照工具說明「呼叫到 true 為止」會永遠呼叫下去。

## Root Cause

- `walk` 只數歷史頁，`replies(of:)` 與 `resolveNames` 不計數。
- `run(in:)` 只接 `SlackError.rateLimited`，其他錯誤越過 `writeManifest`；能接續的資訊其實每頁寫完就有了。
- 結果沒有分辨「還沒讀完」與「再呼叫也不會前進」。

## Proposed Solution

- 一次呼叫的預算是 1000 個請求，歷史頁、回覆頁、姓名查詢合計；在兩則訊息之間檢查，用完就寫入已讀的、記下接續點，回 `stopped_reason: request_budget`。已讀訊息的姓名照查，而且還沒有任何進展時不停，所以每一次被預算停下的呼叫都有進展，重複呼叫一定會結束。
- 預算在回顧窗口內用完時，已讀討論串的書籤要保存，`complete` 照頁數上限在窗口內停下時的規則：新訊息都寫完就是 true，由 `lookback_complete` 與說明交代剩下的。照限流的方式停會永遠讀同一批討論串。
- 每一頁、每一個續讀的討論串合併之後就寫 manifest，不需要列舉錯誤種類，程序被結束也適用。錯誤仍是錯誤結果，多一句說明保留了什麼。
- 沒寫任何訊息、沒移動任何紀錄、又不是 `complete` 的呼叫回 `stopped_reason: no_progress`。

## Non-Goals

- 預算數的是請求，不是時間；等待 `Retry-After` 的時間另計，每次最多 300 秒（#108）。
- 姓名不跨呼叫保存。
- 一頁之內不存進度：處理某一頁時程序被結束，那一頁要重讀。
- `plugins/` 不改；README 的對應說明等釘選新 binary 的版本再改。

## Success Criteria

- `swift test --package-path che-slack-mcp` 全部通過，其中新測試在修改前會失敗。
- `spec-change.py links` 對這個分支回 `ok`。

## Impact

- Affected specs: slack-chat-archive
- Affected code:
  - New: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveBudget.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveBudgetTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveBudgetTestSupport.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveSavedProgressTests.swift
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveManifest.swift, che-slack-mcp/Sources/CheSlackMCPCore/DirectMessageNames.swift, che-slack-mcp/Sources/CheSlackMCPCore/SlackToolHandler.swift, che-slack-mcp/Sources/CheSlackMCPCore/ToolText.swift, che-slack-mcp/Sources/SlackWebLib/SlackReadMethods.swift, che-slack-mcp/Sources/SlackWebLib/SlackReadModels.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
