## Why

指定名稱下載時，程式會按下 LINE 聊天清單中的一列來切換聊天室。在 LINE 26.7 實測，這個動作本身就會讓 LINE 在約 0.12 秒內跳到前景（#170）。工具接著以 `line_activated` 停手，沒有存訊息，也沒有切回原本的聊天室，使用者被留在另一個可能已顯示已讀的聊天室。維護者決定拿掉自動切換。

## What Changes

- `chat_title` 只找已經在 LINE 裡打開的聊天室，主視窗和獨立視窗都算。
- 沒有開著時不按任何一列，不存訊息，回報 `chat_window_not_found`，請使用者打開它、回到原本的 App 後再試一次。
- 只服務於切換與還原的程式、錯誤代碼與測試全部移除。伺服器執行檔不再能執行輔助使用的動作。
- `search_chat_list` 的 `unique` 只表示清單裡沒有別的列可能是這個名稱。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `line-ax-export`: 移除「Switch to one named chat and restore」；「Address an open LINE window by title」寫明沒有打開時的回覆；其餘三項要求拿掉切換的敘述

## Impact

- Affected specs: line-ax-export
- Affected code:
  - New: che-line-mcp/Sources/LineChatKit/AXOpenChat.swift, che-line-mcp/Tests/LineCaptureTests/LoadedDownloadTests.swift
  - Modified: che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/ChatList.swift, che-line-mcp/Sources/LineChatKit/ChatWindow.swift, che-line-mcp/Sources/LineChatKit/LoadedDownload.swift, che-line-mcp/Sources/CheLineMCPCore/Catalog.swift, che-line-mcp/Sources/CheLineMCPCore/LineService.swift, che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatListTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift, che-line-mcp/Tests/ExportAcceptance/test_export.py, che-line-mcp/README.md, plugins/che-line-mcp/README.md, plugins/che-line-mcp/.claude-plugin/plugin.json, .claude-plugin/marketplace.json, README.md, docs/msg-mcp-protocal.md, docs/msg-mcp-comparison.csv
  - Removed: che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Sources/LineChatKit/ChatSelection.swift, che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
