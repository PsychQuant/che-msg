## Problem

第 2 輪 verify（https://github.com/PsychQuant/che-msg/issues/118#issuecomment-6957066083）指出 `telegram-local-reader` 的文字有兩處不準確：

1. Requirement 把「快取的 `type` 與 TDLib 模式不同」寫成只有兩種情況，且原因寫錯。照片為空的 `Photo` 從資料庫載入時被 TDLib 判定為無效內容，換成 `messageUnsupported`，不是 `messageExpiredPhoto`；快取也記了這件事（照片的 id），只是讀取器不解碼照片的 payload。同樣的載入檢查也適用於其他類型。
2. Example「every internal content type has its type and name」寫「the 12 internal types with more than one constructor」，但 `Text` 與 `Photo` 也有兩個 constructor；12 只在回報為 `other` 的類型裡成立。

## Root Cause

fix1 只列出當時知道的兩個例外，並把它們歸因於執行期狀態，沒有對照 TDLib 載入訊息內容時的檢查（`MessageContent.cpp` 的 `parse`，`is_bad` 那一段）。

## Proposed Solution

- 修改 requirement「Reader answers five tools with the TDLib-mode JSON fields」：`type` 只由內部類型決定；與 TDLib 模式的差異以例子說明，不寫成封閉清單；改正空照片的 constructor 與原因；單一表情補上自訂表情。
- 同一 requirement 的 Example 改成在回報為 `other` 的 74 種裡數 12 與 62。
- `TDLibContentTypeNames.swift` 註解、README、CHANGELOG 同步。

## Non-Goals

- 不改程式行為；讓兩個模式一致是 #124 與 #125 的事。
- 不改 v0.10.0 已發布的 CHANGELOG 條目：那些條目說的是 v0.10.0 的行為。
- README 與 CHANGELOG 裡較早的 #72 文字只寫 v0.8.0 沒有標記，由 #127 處理。

## Success Criteria

- `spec-change.py links` 對 change 範圍回 `ok`；`swift test --skip E2ETests` 全部通過。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Sources/TelegramAllLib/LocalReader/TDLibContentTypeNames.swift（註解）, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: (none)
  - Removed: (none)
- Affected specs: telegram-local-reader（修改 requirement「Reader answers five tools with the TDLib-mode JSON fields」的文字與一個 Example）
