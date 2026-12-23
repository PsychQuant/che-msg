## Why

另一個行程佔著 TDLib 時，讀取由本機快取回答。快取裡有 12 種內部內容類型，TDLib 會依紀錄內容或聊天種類選擇 constructor，快取讀取器一直不寫它們的 `content_type`，所以骰子、經連結加入、視訊聊天這類訊息只看得到 `other`，寫進 Markdown 是 `[other]`（PsychQuant/che-msg#137）。讀過 TDLib 1.8.60 的原始碼後確認，這 12 種都不需要解析整段內容：七種看緊接在類型後的一個旗標字，四種再看一兩個固定大小的欄位，一種看聊天種類。

## What Changes

- 快取讀取器依一張封閉的表，為這 12 種訊息寫出 `content_type`，與 TDLib 載入同一筆紀錄後回答的名稱相同。
- 判斷不出來時照舊省略 `content_type`、`type` 維持 `other`：紀錄在需要的欄位之前就斷掉、旗標字有 TDLib 1.8.60 沒定義的位元、論壇主題隱藏或顯示（TDLib 沒有存下這個旗標）、分享的對象是秘密聊天、付費訊息價格所在的頻道在快取裡沒有可讀的紀錄。
- 從快取寫出的 Markdown 因此多了標籤，例如骰子是 `[dice]`；已經在歸檔裡的區塊不重寫。
- 這次改掉 change idd-118-local-cache-content-type 的決定「依內容決定 constructor 的內部類型省略 content_type」。當時的理由是要為每一種寫解析器；診斷查明不需要。它另一個理由仍然成立：TDLib 換版時，這張表要跟既有的名稱表一起重核。

ASSUMPTION: 付費訊息價格（`PaidMessagesPrice`）也讀它的旗標字並檢查位元，讓「紀錄斷掉就省略」對 12 種一致；名稱仍只由聊天種類決定。不是頻道的聊天由 id 就看得出來，不查紀錄。
ASSUMPTION: `RequestedDialog` 有多個 id 而第一個不是使用者時寫 `messageUnsupported`，因為讀到的欄位已經看得出 TDLib 會拒絕；其餘 id 不檢查。

## Non-Goals

- 不解碼內容的其餘部分，也不為快取的訊息加 `content_type` 以外的欄位。
- 不檢查骰子點數或禮物是否有效；TDLib 載入時改成 `messageUnsupported` 的這類紀錄保留原本的名稱（#125）。
- 不處理單一表情的文字訊息（#124）。
- 不猜論壇主題的隱藏與顯示：TDLib 載入後回答的是標題為空的 `messageForumTopicEdited`，跟收到當下的 `messageForumTopicIsHiddenToggled` 不同。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-local-reader`：新增 requirement「Names of content types that depend on the stored record」，並修改「Reader answers five tools with the TDLib-mode JSON fields」。
- `telegram-history-export`：修改「Markdown output format」裡快取骰子的 Example。

## Impact

- Affected specs: telegram-local-reader, telegram-history-export
- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibContentTypeNames.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibMessageDecoder.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase.swift, che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibCacheDatabase+Messages.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderContentTypeTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderStoredRecordTypeTests.swift
  - Removed: (none)
