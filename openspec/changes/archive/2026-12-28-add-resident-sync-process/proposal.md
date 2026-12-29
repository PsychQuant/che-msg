## Why

每個 Claude Code session 的 server 都會在 TDLib 空著時自己開它，所以同一把 auth key 會輪流在不同程序裡使用，而本機快取只有在某個 session 剛好開著 TDLib 時才會更新（#58、#63）。#62 的 Decision 定案：由一個常駐的同步程序獨佔 auth key，一直把資料寫進 TDLib 的資料庫；其他程序只讀那份資料庫。

## What Changes

- 新增 `telegram-all sync run`：常駐的主迴圈，拿同一把 `TDLibProcessLock`，不做閒置關閉。別的程序持有 TDLib 時不開任何東西，之後再試；授權沒有完成時關閉 TDLib、放掉鎖；收到 SIGTERM 或 SIGINT 時關閉 TDLib 再結束。
- 新增狀態檔（JSON、0600、先寫暫存檔再改名），放在鎖的 owner 檔旁邊：PID、TDLib 的版本與 commit、`user_version`、授權狀態、連線狀態、未同步與更新中的秒數、心跳時間。
- 本機讀取器改用狀態檔裡**寫入端**的 TDLib 版本做檢查；沒有狀態檔時照舊。
- 同步程序持有 TDLib 時，快取回答的來源說明與 `auth_status` 寫出心跳是多久以前與連線狀態；心跳過期時說同步程序看起來沒在跑。
- 同步程序的 API 憑證從環境變數讀；沒有時從 Keychain 讀。它不會自己送出電話號碼或 2FA 密碼。
- `archive_chat_to_markdown` 與 `download_message_media` 在同步程序持有 TDLib 時，經一個只有使用者本人能用的 Unix socket 交給它執行。
- 新增 `telegram-all sync install`、`uninstall`、`status`：以 launchd user agent 執行同步程序。plist 不含任何秘密。登入沒有完成，或執行檔在建置目錄或暫存目錄時，`install` 拒絕並說明原因。
- release 多發布一個簽章過的 `telegram-all`。
- `archive-telegram` skill 的 Step 3、README、CHANGELOG 跟著更新。

這個 change 分三步實作：第一步是狀態檔、讀取器與主迴圈，第二、三步是轉交、launchd、release 與文件。只有最後一步封存它。

## Non-Goals

寫在 design.md 的 Goals / Non-Goals。

## Capabilities

### New Capabilities

- `telegram-sync-process`: 常駐同步程序怎麼持有與放開 TDLib、它的狀態檔、它的憑證、轉交兩個歸檔請求的 socket，以及 launchd user agent

### Modified Capabilities

- `telegram-local-reader`: 版本檢查改看寫入端的版本；來源說明寫出同步程序的心跳與連線狀態
- `telegram-tdlib-lifecycle`: 同步程序持有 TDLib 時的工具路由
- `telegram-auth-coordination`: 自動送出憑證的範圍排除同步程序；同步程序持有 TDLib 時的 `auth_status`
- `telegram-all-cli`: `sync` 子命令，以及 `sync run` 的憑證來源
- `telegram-chat-archive`: 兩個歸檔工具由同步程序執行；skill 的 Step 3

## Impact

- Affected specs: telegram-sync-process（新）、telegram-local-reader、telegram-tdlib-lifecycle、telegram-auth-coordination、telegram-all-cli、telegram-chat-archive
- Affected code:
  - New: che-telegram-all-mcp/Sources/TelegramAllLib/Sync/（狀態檔、主迴圈、憑證、轉交、launchd plist）、che-telegram-all-mcp/Sources/telegram-all/SyncCommand.swift、che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/SyncProcessResponses.swift，以及各自的測試
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/（TDLibProcessLock、TDLibCommandSession、TDLibClient、KeychainCredentials、LocalReader/、SenderContext）、che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/（Server、LocalReaderResponses）、che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift、scripts/release/、plugins/che-telegram-mcp/（README、skills/archive-telegram）、che-telegram-all-mcp/README.md、che-telegram-all-mcp/CHANGELOG.md
  - Removed: (none)
