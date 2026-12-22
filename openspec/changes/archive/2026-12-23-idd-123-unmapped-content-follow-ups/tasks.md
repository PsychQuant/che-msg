## 1. 測試（先寫、先失敗）

- [x] 1.1 「Message objects of type other name their TDLib content」的名稱規則：`UnmappedMessageContentTests` 以不是 enum 的值、印成單字的值、帶換行與非 ASCII 字母的 case 斷言 `unknown`；以 `swift test --filter UnmappedMessageContentTests` 驗證
- [x] 1.2 同一條 requirement 的骰子 `value`、訊息層欄位不被蓋掉、所有內容樣本的鍵與訊息層欄位不相交、聯絡人欄位的完整集合；以同一個指令驗證
- [x] 1.3 「Single message media download tool」的兩種錯誤文字：`ArchiveMediaTests` 與 `ArchiveToolTests`；以 `swift test --filter "ArchiveMediaTests|ArchiveToolTests"` 驗證
- [x] 1.4 `get_chat_history` 與 `search_messages` 的說明都提到 `content_type`：`CheTelegramAllMCPTests`；以 `swift test --filter CheTelegramAllMCPTests.CheTelegramAllMCPTests` 驗證

## 2. 實作

- [x] 2.1 `UnmappedMessageContent.swift`：名稱規則與骰子的 `value`；1.1、1.2 通過
- [x] 2.2 `TDLibClient.swift`：`messageToDict` 經由不蓋掉訊息層欄位的合併函式；1.2 通過
- [x] 2.3 `ArchiveMedia.swift` 的錯誤文字與 `Server.swift` 的兩段說明；1.3、1.4 通過

## 3. 文件

- [x] 3.1 README 的聯絡人、骰子與下載錯誤三處，CHANGELOG 的 Behavior change 標記與新條目；以內容審閱確認
- [x] 3.2 `swift test --package-path che-telegram-all-mcp --skip E2ETests` 全部通過
