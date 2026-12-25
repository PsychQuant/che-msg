## Problem

idd-170-fix2 之後，清單列只要不能確定名稱在哪裡結束就拒絕切換。名稱含「, 」的群組永遠選不到，最後訊息含「, 」的一對一聊天室也選不到。維護者 2026-12-25 決定：可能同名才拒絕並提示改名，其他的都可以選。

## Root Cause

- `ChatWindow.row` 要求在按下之前就確定名稱。列標題做不到，但按下之後聊天室上方的名稱可以確認。
- `chat_ambiguous` 的回覆沒有說使用者可以怎麼做。

## Proposed Solution

- 只有一列可能是這個名稱時就接受；兩列以上回 `chat_ambiguous`，回覆提示在 LINE 裡改名。
- 按下後以上方的名稱為準。打開的是另一個聊天室時，按回原本的聊天室，不擷取，回 `other_chat_opened`，並說那個聊天室可能顯示已讀。

## Success Criteria

- `ChatNameTests`、`ChatSelectionTests` 與 `DownloadServiceTests` 的新檢查在修改前失敗、修改後通過；`che-line-mcp` 的全部測試通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: line-ax-export（修改「Read a chat name from LINE 26.7 labels」與「Switch to one named chat and restore」）
- Affected code:
  - Modified: che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/ChatWindow.swift, che-line-mcp/Sources/LineChatKit/ChatSelection.swift, che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Sources/CheLineMCPCore/LineService.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift, che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift, che-line-mcp/README.md, docs/msg-mcp-protocal.md
  - New: (none)
  - Removed: (none)
