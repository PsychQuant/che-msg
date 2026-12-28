## Why

LINE 26.7 的聊天清單有許多列讀不到名稱，數量隨時間改變（#182）。實測找到原因：LINE 更新一列時換了新的按鈕，但那一列仍列著舊的；清單也仍列著已經移除的列。同一時間的清單有 594 列，其中 329 列已不存在，剩下 265 列裡有 158 列指著舊按鈕。

## What Changes

- 列出的按鈕已失效時，改問那一列「你的中央是什麼元件」，並核對它屬於同一列。捲到畫面外、被其他視窗蓋住時也讀得到。
- LINE 回報已移除的列不再計入列數。沒有在時限內回答的列仍算讀不到。
- 搜尋與下載用同一條規則。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `line-ax-export`: 「Find a chat in the LINE chat list by part of its name」加入換掉的按鈕與已移除的列

## Impact

- Affected specs: line-ax-export
- Affected code:
  - New: (none)
  - Modified: che-line-mcp/Sources/LineChatKit/AX.swift, che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/ChatList.swift, che-line-mcp/Tests/LineCaptureTests/ChatListTests.swift, che-line-mcp/README.md
  - Removed: (none)
