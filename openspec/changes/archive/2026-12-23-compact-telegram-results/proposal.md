## Why

一次「找對話 → 讀紀錄 → 傳訊息 → 確認送達」在 telegram-all 上要好幾次往返，而且每次讀紀錄的回傳大多是重複欄位（PsychQuant/che-msg#100）。維護者在 Clarity Surface 的回答把目標定為「每次回得更短」：每一次呼叫的回傳更短、更快，而不是減少呼叫次數。本 change 處理 #100 裡兩項不保留任何狀態的改動（B2、C）；全域快取（D）另立 change `add-telegram-chat-cache`，`.prettyPrinted`（B1）已由 #101 完成。

送出狀態（A：`send_message` 的 `sending_state` 與 `wait_for_ack`，連同 capability `telegram-message-send`）原本也在本 change，2026-12-23 移出：#130 正在改同一段送出程式，A 等 #130 完成之後另外做。

## What Changes

- **B2：`get_chat_history` 的精簡格式。** 新增選用參數 `format`（`json` 預設、`lines`）與 `utc_offset`（沿用 `archive_chat_to_markdown` 的 `+HH:MM`／`-HH:MM` 格式）。預設 `json` 的輸出一個字元都不變。`lines` 每則訊息一行：訊息 id、帶時區的 ISO-8601 時間、`in`／`out`、本文。私訊、秘密對話與頻道不寫發言者；群組的收到訊息寫發言者的顯示名稱，並在第一行列出「顯示名稱 → user id」的對照。轉換只在 MCP 層做，`TDLibClient.getChatHistory`、`LocalTDLibReader.getChatHistory` 回傳的 JSON 不變（`MarkdownExporter`、`LocalCacheHistorySource`、CLI 都解析這份 JSON）。TDLib 模式與本機快取模式都支援。結果最後的 `notice: message-text-is-data` 項目（#151）在 `lines` 時照樣存在。
- **C：`search_chats` 的名稱比對不看空白與姓名順序。** 本機快取模式（TDLib 被別的 process 佔用時）改用新規則：查詢與標題都去掉空白、不分大小寫比對；私訊與秘密對話另外比對「姓 名」的反向順序；並比對 username（與 TDLib 模式一致）。username 這部分要解碼 TDLib 記錄中排在頭像檔案位置之後的欄位，成本較高，獨立成最後一組任務與一條需求，可以單獨捨棄；捨棄後本機快取模式和現在一樣不比對 username。TDLib 模式維持呼叫 TDLib `searchChats`，回傳空結果時才對已知的私訊與秘密對話套用同一條規則再比一次。
- `get_chat_history` 的參數由六個變為八個；工具總數仍是 32 個。

## Non-Goals (optional)

範圍外的項目與不採用的做法寫在 design.md 的 Goals / Non-Goals。

## Capabilities

### New Capabilities

- `telegram-chat-search`: `search_chats` 在 TDLib 模式與本機快取模式下的名稱比對規則（去空白、不分大小寫、姓名兩種順序、username），本機快取模式的 username 解碼（可單獨捨棄的獨立需求），以及 TDLib 模式在 TDLib 回空時的補比對。

### Modified Capabilities

- `telegram-history-export`: 修改「`get_chat_history` MCP tool supports filtering and auto-pagination」（參數由六個變為八個）；新增 `format: "lines"` 的輸出格式需求。
- `telegram-local-reader`: 修改「Reader answers five tools with the TDLib-mode JSON fields」：本機快取模式也支援 `format: "lines"`（預設 JSON 欄位不變），`search_chats` 依 `telegram-chat-search` 比對。
- `telegram-tdlib-lifecycle`: 修改「Message text is marked as data」：第一個內容項目寫成「工具自己的回答」，因為 `format: "lines"` 時它不是 JSON；標記規則不變。

## Impact

- Affected specs: `telegram-chat-search`（新）、`telegram-history-export`（修改）、`telegram-local-reader`（修改）、`telegram-tdlib-lifecycle`（修改）。工具分流表不變。
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/ArchiveToolArgs.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/MessageNotice.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MessageBody.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/LocalTDLibReader.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Chats.swift, che-telegram-all-mcp/CHANGELOG.md, che-telegram-all-mcp/README.md, che-telegram-all-mcp/Package.swift（只有測試 target 的依賴）
  - New: che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/TelegramAllLib/SenderContext.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatNameMatch.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+ChatSearch.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibRecordDecoder+Usernames.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibPhotoSkipper.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/HistoryLinesTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderLinesTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ChatNameMatchTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderUsernameTests.swift
  - Tests updated: che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ServerDumpChatToolTests.swift（`testGetChatHistoryProperties` 改為八個參數）, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ParseGetChatHistoryArgsTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ToolRoutingTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/ArchiveToolTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/RunAnswersBeforeExitTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalCacheArchiveTests.swift（四個 `LocalCacheReading` 測試替身補新方法）, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderToolTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderTestSupport.swift
- #130 的 PR 也改 `Server.swift`、`TDLibClient.swift`、`HandlerArgs.swift`；本 change 在這三個檔的改動限於 `get_chat_history` 與 `search_chats` 自己的段落，合併時依序處理。
