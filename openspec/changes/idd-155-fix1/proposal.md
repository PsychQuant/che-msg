## Problem

#155 的審查找到兩處文字說得比行為多，程式的行為沒有錯：

1. 工具說明把「檔案無法讀寫」也列進「讀到的都會寫入並記錄」。實際上日檔按日期由舊到新寫，中間一個寫不進去時，之前的日檔留著，這一頁不記錄，下一次重讀。
2. README 與規格說每次都在同一個請求被取消的呼叫，重複呼叫一定會結束。一則訊息提到很多還沒查過的人時不成立：它的名字全部查到才寫入，而查到的名字隨呼叫結束就沒了，所以每次都在查名字時被取消，就一直停在那一則。

## Root Cause

改寫說明時把三種錯誤併成一句，沒有分開檔案錯誤；README 的例外只寫了發文者的名字與討論串的第一批回覆，漏了被提到的人。

## Proposed Solution

- 工具說明、README、CHANGELOG 與規格把檔案錯誤分開寫，並把被提到的人寫進例外。
- 程式的行為不變。

## Non-Goals

- 不把查到的名字存下來給下一次呼叫用，也不把沒查完名字的訊息先寫入：前者要新增一種存檔，後者會讓日檔永遠留著使用者代號。這種情況在 #155 之前更糟（整頁都丟掉），而且要一則訊息提到將近 200 個人才會碰到。

## Success Criteria

- 兩個新的 Example 都有測試；測試裡對工具說明的斷言在修改前失敗。行為的斷言在修改前就通過，因為行為沒有改。

## Impact

- Affected specs: slack-chat-archive（修改「Archive concurrency and partial progress」）
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveSavedProgressTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveCancelledPageTests.swift
  - Removed: (none)
