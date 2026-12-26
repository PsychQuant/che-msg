## Why

`download_chat_history` 要求聊天室的完整名稱，但沒有工具查得到完整名稱。`search_chats` 只搜已保存的紀錄，還沒下載過的聊天室一律搜不到。名稱裡有表情符號之類說不出來的字時，使用者只能自己到 LINE 裡看。

## What Changes

- `--exports` 多一項唯讀工具 `search_chat_list`：給名稱的一部分，讀 LINE 的聊天清單，回傳符合的名稱，並標明是否唯一、是否確定完整。
- 不按、不切換、不捲動，不觸發已讀，不要求 LINE 在背景。只比對名稱，不比對也不回傳最後一則訊息。
- 回報有幾列讀不到標題，查無結果時不會被當成聊天室不存在。
- `chat_title` 仍要求完整名稱（#170 的決定不變）。`chat_window_not_found` 的說明改為指向新工具。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `line-ax-export`: 新增「Find a chat in the LINE chat list by part of its name」，並更新兩條列出工具數目的 requirement。

## Impact

- Affected specs: line-ax-export
- Affected code:
  - New: che-line-mcp/Sources/LineChatKit/ChatList.swift, che-line-mcp/Tests/LineCaptureTests/ChatListTests.swift, che-line-mcp/Tests/CheLineMCPCoreTests/ChatListServiceTests.swift
  - Modified: che-line-mcp/Sources/LineChatKit/AX.swift, che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/CheLineMCPCore/Catalog.swift, che-line-mcp/Sources/CheLineMCPCore/LineService.swift, che-line-mcp/Sources/CheLineMCPCore/Server.swift, che-line-mcp/Sources/CheLineMCP/main.swift, che-line-mcp/Tests/ExportAcceptance/test_export.py, tests/che-line-mcp/test_plugin.py, che-line-mcp/README.md, plugins/che-line-mcp/README.md, docs/msg-mcp-protocal.md, README.md
  - Removed: (none)
