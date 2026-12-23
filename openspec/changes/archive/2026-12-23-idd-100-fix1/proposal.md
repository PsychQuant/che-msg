## Problem

驗證 PsychQuant/che-msg#100 的第一輪找到六個缺陷，其中五個改到 requirement 或它的測試：

- `format: "lines"` 的群組裡，成員可以取一個含冒號的名字，讓自己的訊息寫出來與另一個人的訊息逐字相同。`senders` 列出兩個名字，但分不出哪一行是誰。名字以別人的 id 結尾、或夾一個看不見的字元時，也會被看成別人。
- TDLib 找不到對話時，補比對會讀主清單與封存清單。清單還沒載入完時，TDLib 會向 Telegram 要，沒有連線就不回答，呼叫因此沒有時限地等，TDLib 也一直不會關閉；任一份清單出錯則整個呼叫失敗，已經找到的也不回傳。
- 主清單已經湊滿 `limit` 時仍會去要封存清單。
- `search_chats` 的工具說明沒有說「不管空白」只適用於人，讀的模型會把空答案當成群組不存在。
- TDLib 模式的接線寫錯時，沒有任何測試會失敗。

第六個是 README 與 CHANGELOG 的比例寫錯（四分之一是與 #101 之前有縮排的 JSON 比），只改文字。

## Root Cause

- `compact-telegram-results` 的 design 假設 `senders` 足以分辨名字，沒有考慮「名字加分隔」與「本文」可以拼出同一行。
- 同一份 design 寫「`getChats` 讀的是 TDLib 記憶體中的資料」。讀 TDLib 1.8.60（`cb863c16`）的 `MessagesManager.cpp`：`get_dialogs_from_list_impl` 在清單不夠長、也還沒到底時等待載入，`load_folder_dialog_list` 在本機資料庫用完後送出 `GetDialogListQuery`。這是讀原始碼得到的，沒有在真的帳號上執行過。

## Proposed Solution

- 名字裡的冒號寫成 `\:`（反斜線本來就寫成 `\\`），第一個沒有被跳脫的冒號就是名字的結尾。名字與別人相同、含半形括號、或含 Unicode 標為 Default_Ignorable_Code_Point 的字元時，後面加上自己的 id。原本的「再加一次，直到各不相同」不再需要：加了 id 的以各自的 id 結尾，沒加的不含括號。
- 補比對最多 15 秒，湊滿 `limit` 就停。時間到或某個請求失敗時，回傳已經找到的，並多一個以 `search: incomplete` 開頭的內容項目寫出原因，排在 sync 說明之後、notice 之前。
- 工具說明寫明：空白與姓名順序只對人不計較，群組與頻道照原樣輸入，空答案不代表對話不存在。
- 讀 TDLib 物件與選清單的部分抽成純函式並測試；`senderContext` 的接線以完整的參數列檢查。

`TDLibClient.searchChats` 的回傳型別改為 `ChatSearchAnswer`（JSON 與未完成的原因），呼叫端不會漏看未完成。

## Non-Goals

- 看起來相像的可見字母（例如別的文字系統的字母、全形標點）不偵測；`senders` 列有 id，JSON 每則都有。
- 15 秒與 500 個對話都是估計值，沒有在真的帳號上量過。
- 逾時後留在 TDLib 裡的那個請求不取消：TDLib 沒有取消的方法。它不再擋住 TDLib 閒置後關閉。

## Success Criteria

- 500 組隨機的名字與本文（固定種子）寫成行之後，每一行都能讀回發送者的 id 與本文；這個測試在修正前失敗。
- 封存清單不回答或出錯時，已經找到的對話照常回傳並說明未完成；湊滿 `limit` 時不要求封存清單。兩個測試都在修正前失敗。
- 對調 `senderContext` 的參數、封存清單改讀主清單、名與姓對調，三者各自都有測試失敗。

## Impact

- Affected specs: telegram-history-export（修改「`get_chat_history` line format」）、telegram-chat-search（修改「TDLib-mode search falls back to known private chats」）
- Affected code:
  - New: (none)
  - Modified: che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HistoryLines.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift, che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/SyncNote.swift, che-telegram-all-mcp/Sources/TelegramAllLib/ChatNameMatch.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+ChatSearch.swift, che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/HistoryLinesTests.swift, che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SyncNoteTests.swift, che-telegram-all-mcp/Tests/TelegramAllLibTests/ChatNameMatchTests.swift, che-telegram-all-mcp/Tests/E2ETests/TelegramE2ETests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
