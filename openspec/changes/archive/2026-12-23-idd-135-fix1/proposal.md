## Problem

第 1 輪 verify 指出 `release-status`（#135）有四處與規格不符，或規格本身寫錯：

1. 規格說 `make release-status` 在有未發布的版本時以 1 結束、無法判斷時以 2 結束，但 make 把腳本的任何失敗都變成 2；make 還會先印出它執行的指令，所以「沒有 build」時不是一行。
2. `.build/dist` 存在但不能讀時，腳本說沒有 build，以 0 結束。
3. 沒有 `python3` 時，腳本把原因說成 GitHub 的回答不對。
4. 環境變數 `CDPATH` 有值、checkout 用相對路徑指定時，腳本說沒有 build，或去看了另一個同名目錄，以 0 結束。

## Root Cause

規格把腳本的結束碼寫成 make 目標的結束碼，測試只在結束碼為 0 的情況跑過 make。腳本用 glob 找 build，讀不到目錄和目錄是空的結果相同；解析用的 `python3` 失敗時一律當成回答不對；`cd` 在 `CDPATH` 有值時會換到別的目錄並印出路徑。

## Proposed Solution

- 規格改以 `scripts/release/release-status.sh` 為主詞，另寫明經由 make 時的結束碼；make 目標不再印出指令。
- `.build` 或 `.build/dist` 存在但不能讀時，說無法判斷並以 2 結束，不問 GitHub。
- 問 GitHub 之前先確認 `python3` 能執行，不能就說出這個原因。
- 腳本一開始就清掉 `CDPATH`。

## Non-Goals

- 不改 make 目標去保留腳本的結束碼：make 做不到。
- 不改其他發布腳本。

## Success Criteria

- `make test-release` 全部通過；新增的測試在修正之前失敗。

## Impact

- Affected specs: release-status（修改「Builds without a release are listed on request」與「An unanswered question is not an answer」）
- Affected code:
  - Modified: scripts/release/release-status.sh, Makefile, tests/release/test-release-status.sh
  - New: (none)
  - Removed: (none)
