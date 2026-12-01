## Why

`telegram-all` 只能以使用者本人的帳號送純文字（`send_message`）。要交給聯絡人的檔案只能由使用者自己拖進 Telegram，說明訊息和檔案分兩次送出，時間也對不上（PsychQuant/che-msg#116，2026-11-02 與 2026-12-01 各發生一次）。TDLibKit 1.5.2 已經提供傳文件、傳照片、一次送一組的 API，缺的是 MCP 工具，以及「等每個檔案送出成功或失敗」的機制。

## What Changes

- 新增 MCP 工具 `send_document`：以使用者本人的帳號送出一個或多個本機檔案（原檔、不壓縮），可附 caption、可回覆某則訊息。
- 新增 MCP 工具 `send_photo`：以照片送出一個或多個圖片檔，預設壓縮；`compress: false` 時改送原檔；超過 TDLib 壓縮照片上限的圖片自動改送原檔，結果註明。
- 一次超過 10 個檔案時，每 10 個一組依序送出；caption 掛在第一組的第一個檔案。
- 傳送前檢查全部路徑：只接受一般檔案，解開 symlink 後落在 8 項敏感目錄清單內的一律拒絕；`send_photo` 收到非圖片檔整次拒絕。任何一個檔案沒通過檢查，整次一個都不送。
- 工具等待每個檔案的送出結果（成功、失敗、被刪除），逾時預設 300 秒、可由參數調整；逾時的檔案回報「可能仍在上傳或已送出，請先到對話確認再重送」。
- `telegram-all` CLI 的 `send` 指令可以附檔案。
- plugin README 與 `send` skill 把新工具列入「不預先核准、建議 ask 規則」的清單。

## Capabilities

### New Capabilities

- `telegram-file-sending`: 以使用者本人的帳號傳送本機檔案（`send_document`、`send_photo`）的參數、路徑檢查、分組規則、caption 位置、照片壓縮與改送原檔、送出結果的等待與回報。

### Modified Capabilities

- `telegram-all-cli`: `send` 指令新增附檔案的選項。

## Impact

- 程式：che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift（update callback 讀送出結果）、新的 TelegramAllLib 檔案（路徑檢查、送出計畫、送出結果的等待與報告、`TDLibClient` 的傳檔方法）、che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift 與 HandlerArgs.swift（兩支工具）、che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift（`send` 附檔）。
- 測試：che-telegram-all-mcp/Tests 底下的工具名單、routing、sync note 測試，以及新功能的測試。
- 文件：plugins/che-telegram-mcp/README.md、plugins/che-telegram-mcp/skills/send/SKILL.md、plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md、che-telegram-all-mcp/README.md、che-telegram-all-mcp/CHANGELOG.md、README.md（工具數）。
- 套件：新增測試 target `TelegramAllCLITests`（依賴 `telegram-all` 可執行檔 target，測 `send` 的參數解析）。
- 既有規則不變：TDLib 被其他程序占用時，新工具與 `send_message` 一樣回 `tdlib_in_use`；新工具是改變資料的工具，不附未同步提示。
- 依賴不變（TDLibKit 1.5.2-tdlib-1.8.60-cb863c16）。
