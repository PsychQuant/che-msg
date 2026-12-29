## Why

審查拿掉自動切換的改動時，發現幾個邊界會選錯聊天室、存錯內容，或給錯提示（#170）：名稱本身以「, 5人」結尾的群組會找不到或選到另一個聊天室；讀完訊息後到存檔前若換了聊天室仍會存檔；LINE 沒有任何視窗時沒有請使用者打開聊天室；兩列都是「小晴, 5人」時仍標成唯一。

## What Changes

- `chat_title` 最多只去掉一次人數，名稱完全相同的聊天室優先；兩種讀法各符合一個開著的視窗時回報 `chat_ambiguous`。
- 讀完後與寫入前各核對一次視窗仍是同一個聊天室，指定名稱時也核對沒有第二個符合的視窗。
- 確定沒有任何視窗時，指定名稱的下載回報 `chat_window_not_found`；讀不到視窗清單時仍是 `window_unconfirmed`。
- `search_chat_list` 的 `unique` 會把只有名稱與人數的列算進去，並寫明哪些讀不到的列會影響它。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `line-ax-export`: 「Address an open LINE window by title」「Read a chat name from LINE 26.7 labels」「Find a chat in the LINE chat list by part of its name」加上這些邊界

## Impact

- Affected specs: line-ax-export
- Affected code:
  - New: (none)
  - Modified: che-line-mcp/Sources/LineChatKit/AXOpenChat.swift, che-line-mcp/Sources/LineChatKit/ChatWindow.swift, che-line-mcp/Sources/LineChatKit/LoadedDownload.swift, che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift, che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift, che-line-mcp/Tests/LineCaptureTests/ChatListTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift, che-line-mcp/Tests/LineCaptureTests/LoadedDownloadTests.swift, che-line-mcp/README.md, plugins/che-line-mcp/README.md, docs/msg-mcp-protocal.md
  - Removed: (none)
