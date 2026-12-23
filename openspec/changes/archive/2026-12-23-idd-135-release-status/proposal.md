## Summary

`make release-status` 列出這個 checkout 裡已經 build 好、但還沒有發布成 GitHub release 的版本；`make release-signed` 的最後一行說出這個版本還沒發布。

## Motivation

release build 完成之後，只有本機的 `.build/dist/vX/` 目錄知道這個版本還沒發布。v0.10.0 build 好之後停在這一步，沒有任何指令會說出來（#135）。

## Proposed Solution

新增唯讀的 `scripts/release/release-status.sh`，由 `make release-status` 執行：找出 `.build/dist/vX.Y.Z/` 目錄，問 GitHub 一次有哪些 release，再逐一對照。`build-release.sh` 的完整模式在最後多印一行，說 vX 還沒發布並指向這個指令。

## Non-Goals

- 不建 release、不推送、不刪除目錄，也不替人決定何時發布。
- 不加 SessionStart hook：每次開 session 都會多一次 GitHub 查詢，斷網時還會多一行「無法判斷」。
- 不檢查 release 的 asset 是否齊全，也不檢查 plugin 的 pin；那些由 `RELEASING.md` 的步驟與 `make check-sha256` 負責。

## Success Criteria

- 沒有 build 時印一行並以 0 結束，不呼叫 `gh`；有未發布的版本時以 1 結束；`gh` 無法回答時以 2 結束，而且不說「沒有」或「已發布」。
- `make test-release` 全部通過。

## Impact

- Affected specs: 新增 release-status
- Affected code:
  - New: scripts/release/release-status.sh, tests/release/test-release-status.sh
  - Modified: Makefile, scripts/release/build-release.sh, tests/release/test-build-release.sh, RELEASING.md, CLAUDE.md
  - Removed: (none)
