## Problem

合併前的審查指出 `telegram-local-reader` 的兩個 Scenario 說得太滿：只要快取「有」一則音訊或未具名類型的訊息，就保證 `type` 是 `audio` 或 `other`。但讀取器讀到轉傳資訊就停下，這種訊息是 `unknown`；同一份規格的「Undecodable records are reported, not guessed」已經這樣寫。另外，requirement 說單一表情的文字回報為 `text`，沒有測試檢查。

## Root Cause

Requirement 本文有寫「decoded」，兩個 Scenario 的 WHEN 漏了這個條件；fix2 補上單一表情的說明時沒有補 Example。

## Proposed Solution

- 兩個 Scenario 的 WHEN 改成「讀取器解碼到內容」的訊息。
- 新增 Scenario「A named type follows the internal content type, not the payload」與 Example「a one-emoji text stays text」。
- README、CHANGELOG 同步修正：轉傳訊息是 `unknown` 的原因、`unknown` 訊息仍帶讀得到的欄位、舊版寫的歸檔區塊如何處理。

## Non-Goals

- 不改程式行為；讓兩個模式一致是 #124 與 #125 的事。

## Success Criteria

- 新測試通過；`spec-change.py links` 對 change 範圍回 `ok`；`swift test --skip E2ETests` 全部通過。

## Impact

- Affected code:
  - Modified: che-telegram-all-mcp/Tests/TelegramAllLibTests/LocalReaderContentTypeTests.swift, che-telegram-all-mcp/README.md, che-telegram-all-mcp/CHANGELOG.md
  - New: (none)
  - Removed: (none)
- Affected specs: telegram-local-reader（修改 requirement「Reader answers five tools with the TDLib-mode JSON fields」的兩個 Scenario，新增一個 Scenario 與 Example）
