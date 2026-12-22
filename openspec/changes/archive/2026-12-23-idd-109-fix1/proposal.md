## Why

第 1 輪 verify（PsychQuant/che-msg#109）指出四件事：

1. 某一個項目的每次寫入都失敗、而且什麼都沒改時，`save` 放不回原有的值，就把兩個項目都刪掉。原有的那一組其實還在，而且可用。改這張 issue 之前，它會留著。
2. 原有的項目讀不到時，匯入什麼都不寫，但訊息沒有說怎麼清掉那個項目。索引沒有列出那個工作區時，`auth remove` 也不接受它。
3. README 沒寫「可能不成對」與「讀不到所以沒改」這兩種結果，CHANGELOG 沒寫前者。
4. `auth.test` 的 `url` 裡的百分號編碼會先被解開，所以 `a%0Ab.slack.com` 會把換行存進索引，匯入那一行就斷成兩行。

## What Changes

- 放回原有的值時，兩個都試；有一個失敗，就再讀一次兩個項目。都還是原有的值就留著，不是或讀不到才刪掉。結果的文字改成「仍存著」，放回去與沒有變過都適用。
- 讀不到原有項目的訊息說明兩個清掉它的方法：`slack-all auth remove <team_id>`，或在索引沒有列出該工作區時，到「鑰匙圈存取」刪掉。
- `domain` 只接受由 ASCII 字母、數字、連字號組成的一段，其他沿用原本的 domain。
- README 與 CHANGELOG 補上全部的結果。

## Non-Goals

- 不改 `auth remove` 接受哪些工作區。
- 不檢查瀏覽器或桌面版清單裡的 domain。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `slack-credentials`: 放不回原有的值時先看項目裡是什麼、讀不到時的訊息、`domain` 接受的字元。

## Impact

- Affected specs: slack-credentials
- Affected code:
  - New: (none)
  - Modified: che-slack-mcp/Sources/SlackWebLib/SlackCredentialStore.swift, che-slack-mcp/Sources/SlackWebLib/SlackAuthTest.swift, che-slack-mcp/Tests/SlackWebLibTests/CredentialPairTests.swift, che-slack-mcp/Tests/SlackWebLibTests/KeychainStoreTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/AuthImportTests.swift, che-slack-mcp/Tests/SlackAllCoreTests/ImportIdentityTests.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md
  - Removed: (none)
