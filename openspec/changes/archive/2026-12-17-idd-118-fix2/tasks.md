## 1. 測試

- [x] 1.1 Reader answers five tools with the TDLib-mode JSON fields：行為不變，既有測試 `LocalReaderContentTypeTests.testEveryInternalContentTypeHasItsTypeAndName`（標記 `spec-example: telegram-local-reader / every internal content type has its type and name`）斷言的數目與改寫後的 THEN 一致（回報為 `other` 的 74 種裡 12 種沒有 `content_type`、62 種有）；以 `swift test --skip E2ETests` 驗證

## 2. 文字

- [x] 2.1 `TDLibContentTypeNames.swift` 的註解、README、CHANGELOG 照修改後的 requirement 改寫；CHANGELOG 的 #117、#118 條目放在 `## [Unreleased]`，不在已發布的 `## [0.10.0]`；README 與 CHANGELOG 不再說快取回答沒有 `content_type`；以 `grep -n "do not have it yet\|do not have .content_type. yet\|messageExpiredPhoto" che-telegram-all-mcp/README.md che-telegram-all-mcp/CHANGELOG.md openspec/changes/idd-118-fix2/specs/telegram-local-reader/spec.md` 沒有結果與內容審閱確認
