## Problem

`download_chat_history` 指定 `chat_title` 時一律回報 `chat_window_not_found`。LINE 26.7 的清單列標題是「名稱, 最後訊息, 日期」（群組是「名稱, N人, 最後訊息, 日期」），群組標頭是「名稱, N人」，標頭旁唯一的靜態文字是廣告標記「AD」。

## Root Cause

- `ChatControls.namedCell` 要求列標題等於 `chat_title`。
- `ChatWindow.title` 取訊息區旁唯一的 `AXStaticText`，26.7 的那一個是廣告標記。
- 群組標頭的人數沒有去掉就比較。

## Proposed Solution

- 標頭名稱取分隔線（`AXGrowArea`）之後第一顆有標題的按鈕，去掉人數；「AD」與控制項的標題都不是名稱。
- 清單列等於名稱，或以「名稱, 」開頭而且後面至少還有兩段，才算符合；只接受唯一一列。
- 名稱含逗號時，單看標籤分不出名稱到哪裡為止，所以按下之後核對標頭；打開的是同一列的另一種讀法時，按回原聊天室並回報 `chat_ambiguous`。
- 先前存成「AD」的片段當作沒有名稱；核對成功而且這次讀到名稱時，補上名稱。

## Non-Goals

- 清單列完全讀不到標題（`-25202`）時的讀法，以及切換把 LINE 帶到前景：兩者都要在真的 LINE 上量，另開 issue。

## Success Criteria

- `LineCaptureTests` 與 `LineLocalReaderTests` 的新測試在修正前失敗、修正後通過；`che-line-mcp` 的全部測試通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: line-ax-export（新增「Read a chat name from LINE 26.7 labels」，修改「Switch to one named chat and restore」）
- Affected code:
  - Modified: che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/ChatWindow.swift, che-line-mcp/Sources/LineChatKit/ChatSelection.swift, che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Sources/LineChatKit/LoadedDownload.swift, che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift, che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift, che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift, che-line-mcp/README.md, plugins/che-line-mcp/README.md
  - New: che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift
  - Removed: (none)
