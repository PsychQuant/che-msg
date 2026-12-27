## Problem

規格 `telegram-auth-error-reporting` 的「Every TDLib request reports TDLib's code and message」說，`create_group` 的讀回失敗是工具唯一不會因此結束的 TDLib 錯誤。這不正確：傳檔、搜尋聊天室、歸檔、沒載入過的聊天室與讀不到的傳送者名稱也會繼續（#186）。

## Root Cause

#172 加這一句時只看了 `create_group`，沒有對照其他工具自己的 requirement。

## Proposed Solution

改成：工具因 TDLib 錯誤而結束時，這樣回報；工具遇到 TDLib 錯誤之後繼續的情況，由那個工具自己的 requirement 定義。`create_group` 當作例子留著。

## Non-Goals

- 改變任何工具的行為。

## Success Criteria

- 這一句不再說自己是唯一的例外；其餘文字與 scenario 不變。

## Impact

- Affected code: none
- Affected specs: telegram-auth-error-reporting（修改一條 requirement 的文字）
