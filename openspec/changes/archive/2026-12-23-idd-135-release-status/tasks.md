## 1. release-status

- [x] 1.1 Builds without a release are listed on request：以假的 `gh` 涵蓋沒有 build、已發布、未發布、只有 draft、同時兩個版本、比較號碼大小；以 `tests/release/test-release-status.sh` 驗證
- [x] 1.2 [after: 1.1] An unanswered question is not an answer：`gh` 不存在、失敗或回答別的東西時以 2 結束並說無法判斷；以 `tests/release/test-release-status.sh` 的「gh missing, failing, or answering something that is not the releases」驗證
- [x] 1.3 [after: 1.1] `Makefile` 加上 `release-status` 目標、`help` 的一行，並把新測試放進 `test-release`；以 `make release-status` 那一例與 `make test-release` 驗證

## 2. build 結束時的提示

- [x] 2.1 [after: 1.1] The release build says that it is not a release：完整模式的最後一行；以 `tests/release/test-build-release.sh` 的 full mode 與 `--sign-only` 兩例驗證

## 3. 文件

- [x] 3.1 [after: 1.3] `RELEASING.md` 第 5、8 步與 Tests 段、`CLAUDE.md` 的 Makefile 那一列與測試組數；以內容審閱與 `make check-pins` 驗證
