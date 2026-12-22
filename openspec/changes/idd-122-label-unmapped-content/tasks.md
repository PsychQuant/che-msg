## 1. 測試（先寫、先失敗）

- [x] 1.1 「Labels of messages of type other」：`UnmappedMessageLabelTests` 對表裡每一列比對 dump 與歸檔的內文，另測缺欄位、換行與形狀不對的 `content_type`；以 `swift test --filter UnmappedMessageLabelTests` 驗證
- [x] 1.2 「Markdown output format」：`formatMarkdown` 寫出聯絡人、單一表情與 `unknown`；快取裡的聯絡人與骰子經 `dumpChatToMarkdown`；以同一個指令與 `swift test --filter LocalReaderContentTypeTests` 驗證
- [x] 1.3 「Day file format」：同一個表情從 TDLib 與快取的內文相同；舊版的 `[other]` 區塊再歸檔兩次不變，暫時區塊只升級一次；以 `swift test --filter UnmappedMessageLabelTests` 驗證
- [x] 1.4 同一條 requirement 既有的兩個 Example（day file、block written from the local cache）的測試補上標記；以 `spec-change.py links` 驗證

## 2. 實作

- [x] 2.1 `MessageBody.swift` 放唯一的表與欄位組合，`MarkdownExporter.swift`、`ArchiveDayFile.swift` 只改說明；1.1 到 1.3 通過

## 3. 文件

- [x] 3.1 「Archive from the local cache」的括號、`archive_chat_to_markdown` 的說明、README 的 dump 與歸檔段落、快取段落，CHANGELOG 條目；以內容審閱確認
- [x] 3.2 `swift test --package-path che-telegram-all-mcp --skip E2ETests` 全部通過
