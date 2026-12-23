## Why

`dump_chat_to_markdown` 與 `archive_chat_to_markdown` 對每一則 `type` 為 `other` 的訊息都只寫 `[other]`，雖然訊息 JSON 已經說得出是哪一種內容（#117、#118），其中七種還帶欄位。單一表情的訊息在 TDLib 模式就是 `other`，所以很常見。歸檔的區塊寫了就不再改，每跑一次舊版，就多留下一批 `[other]`（PsychQuant/che-msg#122）。

## What Changes

- `type` 為 `other` 的訊息依 `content_type` 寫出內容，兩個 Markdown 寫檔共用同一張封閉的表：單一表情寫表情本身（與快取回答的文字訊息相同）；聯絡人 `[contact] <名字>`；地點 `[venue] <名稱>, <地址>`；骰子 `[dice] <表情> <點數>`；`[call]`、`[story]`、`[pin]`；其他寫 `[other: <content_type>]`；沒有 `content_type` 的仍是 `[other]`。
- 從本機快取寫出的訊息依 `content_type` 得到標籤，沒有細節；12 種沒有 `content_type` 的內部類型仍是 `[other]`（#137）。
- 已經在歸檔裡的區塊不重寫；帶暫時標記的區塊照舊由下一次經過 TDLib 的呼叫升級。

ASSUMPTION: 標籤採診斷建議的選項 1（短名稱、單一表情寫成表情）；其他選項是全部寫 `[other: X] <細節>` 或全部寫 `[X] <細節>`。診斷表沒寫到的邊界取最保守的：缺的欄位連分隔符號一起省略；沒有表情的 `messageAnimatedEmoji` 寫 `[other: messageAnimatedEmoji]`；形狀不像 constructor 名稱的 `content_type` 不寫出來。

## Non-Goals

- 不改訊息 JSON，不讓快取讀取器解碼更多內容（#137）。
- 不下載未對應類型的檔案（#102）。
- 不重寫既有歸檔裡的 `[other]`。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-history-export`：新增 requirement「Labels of messages of type other」，並修改「Markdown output format」。
- `telegram-chat-archive`：修改「Day file format」；「Archive from the local cache」列出快取區塊缺哪些東西的括號加上 `other` 訊息的細節。

## Impact

- Affected specs: telegram-history-export, telegram-chat-archive
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/MessageBody.swift, che-telegram-all-mcp/Sources/TelegramAllLib/MarkdownExporter.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ArchiveDayFile.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift（`archive_chat_to_markdown` 說明的一句）, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/UnmappedMessageLabelTests.swift
  - Removed: (none)
