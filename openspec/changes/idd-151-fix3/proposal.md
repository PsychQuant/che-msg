## Problem

前面的修正（PsychQuant/che-msg#151）擋住了 `.claude` 目錄，但代理也會在其他目錄載入固定檔名的指示檔：

- `dump_chat_to_markdown` 的 `output_path` 可以是專案裡的 `CLAUDE.md` 或 `AGENTS.md`，別人的訊息就會被當成指示載入，原本的檔案也會被取代。
- 別人傳來名為 `CLAUDE.md` 的文件時，歸檔與下載工具照原檔名存成 `media/<message_id>/CLAUDE.md`。Claude Code 讀取那個目錄裡的檔案時會載入它，而檔名是傳送者決定的。

## Root Cause

路徑檢查只看目錄名稱，沒有看檔名；媒體檔名的清理只處理路徑分隔字元、控制字元與長度，沒有考慮代理會依檔名載入。

## Proposed Solution

- 一份封閉清單，只放在一個地方：`CLAUDE.md`、`CLAUDE.local.md`、`AGENTS.md`、`GEMINI.md`，比對時不分大小寫。大小寫用檔案系統的方式摺疊，所以 `AGENT` + U+017F + `.md` 也算。
- dump 的最後一段是清單裡的名稱就拒絕，原路徑與解開 symlink 之後的路徑都看；TDLib 模式、本機快取與 CLI 共用同一個檢查。
- 媒體檔名是清單裡的名稱時，存檔時在前面加底線，不拒絕；歸檔與 `download_message_media` 共用同一個命名。
- 已經用舊檔名存下的檔案不動。日檔的連結指向目錄 `media/<message_id>/`，判斷「已有檔案」也只看目錄裡有沒有一般檔案，所以連結有效、不會重新下載，也不會刪除。

這推翻 idd-151-fix2 的一條 Non-Goal：「`.claude` 以外、代理也會讀的檔案不拒絕」。

## Non-Goals

- 清單以外的檔名（例如 `SKILL.md`）不處理。
- 不替舊歸檔改檔名：那些檔案仍可能被載入，README 說明可以自己改名。

## Success Criteria

- 四個檔名、大小寫不同、指向這種檔案的 symlink，在 TDLib 模式與本機快取都被拒絕，相近的檔名照常寫；測試在修改前失敗。
- 新下載的檔案存成加底線的名稱，第二次執行不重新下載；舊檔案在歸檔、重試與單檔下載之後內容與檔名都不變。

## Impact

- Affected specs: telegram-history-export（新增「A dump is not written to an agent instruction file」）、telegram-chat-archive（修改「Media download into the archive」）
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/AgentInstructionFile.swift
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveLocation.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveMedia.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ScalarPath.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ArchiveMediaTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
