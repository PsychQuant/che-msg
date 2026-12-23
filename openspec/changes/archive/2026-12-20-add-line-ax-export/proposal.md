## Why

使用者希望指定 LINE 聊天室後，在背景取得已載入的訊息，接著在本機搜尋，過程中不碰滑鼠或搶焦點。現有外掛依座標移動游標與點擊，無法滿足這項需求。

維護者在 #139 確認 LINE 26.7.0 的繁體中文選單可用輔助使用操作，但存檔視窗關閉時曾搶走焦點。使用者要求比照 che-ical-mcp 提供授權入口，並希望在 che-msg 裡直接指定目標視窗，不必手動切換。

## What Changes

- 新增 `CheLineMCP --setup` 與 `--check-accessibility`。支援按 App 授權的系統只請求 LINE，未取得授權時不執行操作。
- **BREAKING**：MCP 及不帶選項的 `line-capture save` 只擷取已載入訊息。以輔助使用介面核對選定聊天室，資料不足、重疊不明或未授權時停止。永不自動開啟儲存視窗。保留使用者明確選擇的舊版匯出指令及其 26.7.0 選單支援。
- 使用預設私有目錄的 `--exports` 新增 download_chat_history。保留唯讀模式，下載不接受自訂輸出位置。未提供目標時沿用原本的單一聊天室流程，指定 `chat_title` 時依完整名稱尋找唯一背景視窗或聊天清單項目。若須切換，下載後還原原聊天室。將此外掛登記在 che-msg，啟動時不觸發授權或操作 LINE。

- 增加獨立的 macOS 輔助使用工具，唯讀檢查控制項，以及由使用者明確選擇的單次匯出流程。不使用滑鼠、座標點擊、剪貼簿或全域按鍵。
- 在私有目錄保存背景取得的局部記錄，可和舊匯出檔唯一核對時才接續。只有明確選用的互動命令可執行儲存視窗流程。
- 以獨立模式提供指定本機文字檔的唯讀 MCP 查詢，回報匯出來源、缺漏、時區與分頁範圍。
- 保留原生 Path 0 讀取器與既有外掛，二者不自動觸發此流程。
- 將「開啟儲存視窗」與「確認新檔可讀」分別驗證。接續既有視窗須明確選用 `save --current-panel`，不重送選單指令。

## Capabilities

### New Capabilities

- `line-ax-export`: 不移動滑鼠的 LINE 單一聊天室匯出與匯出檔的本機查詢。

### Modified Capabilities

無。

## Impact

影響 che-line-mcp/ 的 Swift 套件、測試、使用說明、docs/msg-mcp-protocal.md、docs/msg-mcp-comparison.csv、外掛入口和 .claude-plugin/marketplace.json。操作介面的執行檔需要 macOS 輔助使用授權，讀取匯出檔的 MCP 無須此權限。
