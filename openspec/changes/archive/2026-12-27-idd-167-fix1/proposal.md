## Problem

審查 #167 的修改時找到幾個缺陷：

1. 一次呼叫查完一則訊息的名字、又停在下一則訊息時，先前記住的名字被取代，前一則就以 id 寫入，而且不會再改。
2. 封存還在跑的時候，別的工具呼叫發現它的工作區已經移除；封存停下來後又把記住的東西放回去。
3. 訊息已經寫進當天的檔案、呼叫卻在後一天的檔案失敗時，那則訊息的名字還留著。
4. 討論串的 `latest_reply` 變了、那次讀取失敗、之後又變回來時，舊的空回覆還在用。
5. 續讀討論串時，只被提到的人也被當成還沒查名字的寄件人，不受請求預算限制。
6. README、CHANGELOG、工具說明寫的比程式做的多。

## Root Cause

記住的名字只有一個位置，跟著最後停下的那一則訊息走；存回記憶時不看工作區是否在中途移除；清除的時機在整批寫完之後；空回覆只在讀完之後才更新。

## Proposed Solution

- 名字依訊息分開記，合併進當天的檔案時就刪掉那一則的。
- 記下每個工作區最後一次被發現移除的次序；在那之前開始的呼叫不再存回記憶。
- 列到討論串時，`latest_reply` 或回覆進度不同就先刪掉記住的空回覆，再讀。
- 只替真正寄出回覆、名字還不知道的寄件人保留請求。規格原本就這樣寫，所以只補測試。
- 文字改成與程式一致，包括擴大 `thread_lookback_days` 時可能要多呼叫一次。

## Non-Goals

- 擴大視窗的那一次呼叫不會自動清掉記住的空回覆，只寫清楚。
- 不改上限與請求預算。

## Success Criteria

- 前五項各有測試，修改前失敗、修改後通過；`swift test --package-path che-slack-mcp` 全部通過。

## Impact

- Affected specs: slack-chat-archive
- Affected code:
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveMemory.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveMemoryTestSupport.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveMemoryTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveRememberedNamesTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveEmptyThreadTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveCancelledPageTests.swift
