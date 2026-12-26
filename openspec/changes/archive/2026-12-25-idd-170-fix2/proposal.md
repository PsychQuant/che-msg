## Problem

- 清單列 `小明, 小華, 3人, 好, 昨天` 被讀成群組「小明, 小華」。它也可能是一對一聊天室「小明」，最後訊息是「小華, 3人, 好」。照現在的讀法會按下它，LINE 停在另一個聊天室。
- 沒讀到名稱的擷取，同時和有名稱的聊天室與存成「AD」的片段重疊時，直接算進前者。沒有名稱可以證明，應該回 `ambiguous_overlap`。

## Root Cause

- `ChatWindow.row` 把任何位置的「N人」都當成名稱結束的證據，但最後訊息是別人寫的。
- `LoadedLibrary.match` 只要有名稱的聊天室符合就回它，沒有看擷取本身有沒有名稱。

## Proposed Solution

- 「N人」緊接在第一段之後，或剛好三段時，名稱才確定。其他的列在按下之前回 `chat_ambiguous`。代價是名稱含「, 」的群組不能指定切換，README 寫明。
- 只有擷取有名稱、而且與符合的聊天室相同時，才不看「AD」片段；否則符合的要在全部聊天室裡只有一個。

## Success Criteria

- `ChatNameTests` 與 `LoadedLibraryTests` 的新檢查在修正前失敗、修正後通過；`che-line-mcp` 的全部測試通過；`spec-change.py links` 回 `ok`。

## Impact

- Affected specs: line-ax-export（修改「Read a chat name from LINE 26.7 labels」）
- Affected code:
  - Modified: che-line-mcp/Sources/LineChatKit/ChatWindow.swift, che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift, che-line-mcp/Tests/LineCaptureTests/ChatNameTests.swift, che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift, che-line-mcp/README.md
  - New: (none)
  - Removed: (none)
