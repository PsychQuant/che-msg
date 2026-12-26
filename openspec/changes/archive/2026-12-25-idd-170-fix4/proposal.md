## Problem

擷取途中，原本的聊天室收到一則訊息，裡面有單獨的「N人」（例如「晚餐, 3人, 7點」）時，它的清單列就不再符合自己的名稱。程式找不到回去的列，回 `restore_unconfirmed`，LINE 停在另一個聊天室。

## Root Cause

- `AXChatNavigator.select` 每次按下之前都重新用名稱找列，要求那一列是唯一可能的一列。切換前已經核對過、也記住了那一列的元件，這個要求多餘，而且最後訊息會變。

## Proposed Solution

- 按下時認切換前核對過的元件。它的標題只要仍以那個名稱開頭就按，打開的是誰由上方的名稱確認。
- 規格與 README 寫明剩下的限制：「N人」在最後訊息裡時，用名稱找不到那個聊天室；另有同名聊天室時會選那一個。

## Success Criteria

- `ChatNameTests` 的新檢查在修正前失敗、修正後通過；`che-line-mcp` 的全部測試通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: line-ax-export（修改「Read a chat name from LINE 26.7 labels」與「Switch to one named chat and restore」）
- Affected code:
  - Modified: che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/README.md
  - New: (none)
  - Removed: (none)
