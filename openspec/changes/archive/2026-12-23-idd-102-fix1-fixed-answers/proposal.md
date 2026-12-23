## Problem

#102 的 requirement 說，任何工具或 library 方法的答案都不會變成空物件。但匯出與封存的摘要，以及認證、登出、錯誤這些內容固定的回覆，仍保留原本的備援文字，requirement 沒有寫出這個例外。

## Root Cause

例外只寫在提案的 Non-Goals，沒有寫進 requirement。

## Proposed Solution

把例外寫進 requirement：這些回覆只有字串、整數、布林與 null，不受這條規定約束。

## Non-Goals

- 不改程式的行為。

## Success Criteria

- requirement 的每一句都與程式相符。

## Impact

- Affected specs: telegram-all-lib
- Affected code:
  - Modified: che-telegram-all-mcp/Tests/TelegramAllLibTests/JSONRefusalTests.swift
  - New: (none)
  - Removed: (none)
