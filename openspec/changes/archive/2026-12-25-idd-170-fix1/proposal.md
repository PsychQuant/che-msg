## Problem

#170 第 1 輪審查找到五個問題：

- 先前存成「AD」的片段核對成功、但沒有新訊息時，名稱不會補上。
- 「AD」片段會和已有真名的聊天室搶比對，兩者都重疊時每次都回 `ambiguous_overlap`。
- 原聊天室的列讀不到標題時，名稱以它開頭的群組會被當成回去的路，LINE 停在第三個聊天室。
- 打開過別的聊天室再按回來時，回覆仍寫「未改用其他聊天室」。
- `docs/msg-mcp-protocal.md` 沒有說明列標題的讀法。

## Root Cause

- `LoadedLibrary.update` 在沒有新訊息時先回了 `current`；`match` 把「AD」片段和其他聊天室一起比對。
- 清單列只要以名稱開頭就算符合，沒有分辨那是不是唯一的讀法。

## Proposed Solution

- 列標題決定得出唯一的名稱時才拿來比對：「N人」之前的部分，或剛好三段時的第一段。決定不了就在按下之前回 `chat_ambiguous`，原聊天室與目標都一樣。因此不需要「打開後再按回來」，拿掉那一段。
- 核對成功就補上名稱；先比對其他聊天室，都不符合才比對「AD」片段。
- 更新文件。

## Success Criteria

- `ChatNameTests` 與 `LoadedLibraryTests` 的新檢查在修正前失敗、修正後通過；`che-line-mcp` 的全部測試通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: line-ax-export（修改「Read a chat name from LINE 26.7 labels」與「Switch to one named chat and restore」）
- Affected code:
  - Modified: che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/ChatWindow.swift, che-line-mcp/Sources/LineChatKit/ChatSelection.swift, che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift, che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift, che-line-mcp/README.md, docs/msg-mcp-protocal.md
  - New: (none)
  - Removed: (none)
