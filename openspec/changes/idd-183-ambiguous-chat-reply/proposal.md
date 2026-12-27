## Problem

1. README 寫「目前開著的聊天室是這種列時，也不會切換」。清單裡另有一個同名的聊天室時，其實會切換，擷取後回到那個同名的聊天室並回報成功。規格也沒有寫。
2. `chat_ambiguous` 的回覆不分是要下載的名稱重複，還是目前開著的聊天室名稱重複。是後者時，使用者找不到第二個要下載的名稱。

## Root Cause

- 最後訊息裡單獨的「N人」讓開著的聊天室那一列被當成別的聊天室，所以同名的另一列成了唯一可能的一列。#170 決定不改這個行為，但只寫了要下載的聊天室那一半。
- 兩個名稱用同一個原因碼拒絕，組回覆時已經分不出是哪一個。

## Proposed Solution

- README 與規格寫明：這種情況會回到同名的另一個聊天室，並回報成功。
- 拒絕時分成三種內部原因碼：要下載的名稱不唯一、開著的聊天室名稱不唯一、只有一列同時符合兩者。回覆的 `reason` 一律是 `chat_ambiguous`，`message` 說明是哪一種、要改哪一個聊天室的名稱，不寫出聊天室名稱。

## Non-Goals

- 不改選列與切換的規則。

## Success Criteria

- 要下載的名稱、開著的聊天室名稱、同一列各有回覆的測試，修改前失敗、修改後通過；`swift test --package-path che-line-mcp` 全部通過。

## Impact

- Affected specs: line-ax-export（修改「Switch to one named chat and restore」與「Read a chat name from LINE 26.7 labels」）
- Affected code:
  - Modified: che-line-mcp/Sources/LineChatKit/ChatControls.swift, che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift, che-line-mcp/Sources/CheLineMCPCore/LineService.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift, che-line-mcp/README.md, docs/msg-mcp-protocal.md
  - New: (none)
  - Removed: (none)
