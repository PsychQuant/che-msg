## Problem

審查指出 #104 的一個缺陷，離線重現過：呼叫輪流使用兩個 `after_ts`，而那個範圍早就歸檔過、重讀一次就用完預算時，被切斷的討論串不再往前。12 則 60 天前的訊息（每頁一則）、一個更早的 40 則回覆的討論串、預算 13，每次呼叫都寫入 0 則，卻回 `request_budget`，說再呼叫會接著讀。

## Root Cause

`continueThreads` 在預算用完時，要等這次呼叫「還沒推進過」才繼續一個討論串。重讀已歸檔的訊息也算推進。idd-104-fix1 拿掉了把它歸零的規則；那條規則比對 manifest，而範圍的紀錄每次都換成另一個下界，比對起來也像有推進。

## Proposed Solution

- 這次呼叫沒有寫入新訊息時，不論預算剩多少，都繼續一個被切斷的討論串。判斷看寫入的則數，不看 manifest 有沒有變。
- CHANGELOG 與 README 說清楚：用同樣的引數再呼叫才保證會結束；換一個引數會從最新的訊息重讀它的範圍。

## Non-Goals

- 不替每個下界各留一份範圍紀錄。輪流使用不同下界、而預算到不了下界時，範圍本身仍然每次從頭讀。

## Success Criteria

- `swift test --package-path che-slack-mcp` 全部通過，其中新測試在修改前會失敗。
- `spec-change.py links` 對這個分支回 `ok`。

## Impact

- Affected specs: slack-chat-archive
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveBudget.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveBudgetTests.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
