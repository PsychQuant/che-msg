## 1. 請求

- [x] 1.0 `TelegramAPI` 可在測試中換掉 `URLSession`，公開的 `init(token:)` 照舊用 `URLSession.shared`；以 `swift build --package-path che-telegram-bot-mcp` 驗證
- [x] 1.1 Values that are not valid JSON are reported as errors：NaN、無限大與 `Date` 的請求參數丟出帶方法名稱的錯誤，而且沒有 HTTP 請求；以 `TelegramJSONTests.testARequestParameterThatIsNotJSONIsRefused`（標記 `coordinates that are not finite, and a date as the chat id`）驗證
- [x] 1.2 [after: 1.1] 被拒絕的呼叫之後，下一個呼叫照常送出；以 `TelegramJSONTests.testTheNextCallAfterARefusedOneIsSent`（標記 `a call after a refused one`）驗證

## 2. 回答

- [x] 2.1 [after: 1.1] MCP 工具的回答與 `telegram-bot` 的輸出用同一個函式寫成文字，不合法時的錯誤說明 Telegram 已經執行；以 `TelegramJSONTests.testAnAnswerThatIsNotJSONIsRefused`（標記 `an answer holding NaN`）驗證
- [x] 2.2 [after: 2.1] 套件裡只有一個檔案直接呼叫 `JSONSerialization.data(withJSONObject:)`；以 `TelegramJSONTests.testOnlyOneFileWritesJSON` 驗證

## 3. 文件

- [x] 3.1 [after: 2.1] CHANGELOG 的 Unreleased 說明新的錯誤與 `TelegramError` 新增的 case；以內容審閱驗證
