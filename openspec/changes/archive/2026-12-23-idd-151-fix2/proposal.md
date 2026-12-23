## Problem

第一個 change（idd-151-untrusted-text-boundaries，PsychQuant/che-msg#151）留下兩個缺口：

- `dump_chat_to_markdown` 把別人的訊息寫成一個 `.md` 檔，`output_path` 卻可以在 `.claude` 目錄裡，例如 `.claude/rules/x.md`。Claude Code 會把它當成指示載入。歸檔與下載工具已經拒絕這種位置。
- `forward_messages` 的回答帶著被轉傳的訊息文字，那是別人寫的，卻沒有「訊息文字是資料」的標示。

## Root Cause

第一個 change 把兩者列為 Non-Goals。dump 當時只靠 `CHE_TELEGRAM_ALL_EXPORT_ROOT`，沒有設定時就沒有任何限制；`forward_messages` 則被當成寫入類工具，沒有看它的回答裡有什麼。測試只固定了哪五個工具有標示，沒有要求每個工具都分類，所以漏掉的不會被發現。

## Proposed Solution

- 兩條 dump 寫入路徑共用的路徑檢查加上 `.claude` 的判斷，用歸檔的同一個判斷，有沒有設定匯出根目錄都一樣；在讀任何訊息之前拒絕，錯誤說明原因與沒有寫入任何東西。
- `forward_messages` 的回答與說明加上標示。
- 測試把每個工具依「回答帶不帶別人寫的訊息文字」列進三張清單之一，沒列的就失敗；另外對照原始碼，把訊息或聊天轉成 JSON 的工具不能列成沒有訊息文字。

這推翻第一個 change 的兩條 Non-Goals：「`dump_chat_to_markdown` 不改」與「寫入類工具（例如 `forward_messages`）的回答不標示」。

ASSUMPTION: `telegram-all history --dump-markdown` 走同一個檢查，所以也會拒絕，相對路徑以目前目錄解讀。寫出來的檔案一樣會被載入，沒有理由讓它例外。

## Non-Goals

- `send_message`、`edit_message`、`create_group` 的回答不標示：裡面只有這次呼叫自己的文字。
- 只帶名稱的回答（`get_user`、`get_contacts`、dump 的 `senders` 等）不標示：沒有訊息文字。
- dump 在 git 工作樹裡不加 `warning`。
- `.claude` 以外、代理也會讀的檔案（例如專案最上層的 `CLAUDE.md`）不拒絕，README 照實說明。

## Success Criteria

- 直接在 `.claude` 裡、大小寫不同、經過 symlink 的路徑，在 TDLib 模式與本機快取都被拒絕，一般路徑照常寫；測試在修改前失敗。
- `forward_messages` 的回答最後一項是標示；漏列任何一個工具時測試失敗。

## Impact

- Affected specs: telegram-history-export（新增「A dump is not written inside a .claude directory」）、telegram-tdlib-lifecycle（修改「Message text is marked as data」）
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveLocation.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/MessageNotice.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/MessageNoticeTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/MarkdownExporterContractTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: (none)
  - Removed: (none)
