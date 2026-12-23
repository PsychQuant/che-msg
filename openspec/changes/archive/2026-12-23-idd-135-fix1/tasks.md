## 1. release-status

- [x] 1.1 Builds without a release are listed on request：`CDPATH` 有值時，相對路徑仍指向這個 checkout；以 `tests/release/test-release-status.sh` 的「a relative checkout with CDPATH set」（標記 `a relative directory with CDPATH set`）驗證
- [x] 1.2 經由 make 時只印腳本的輸出，腳本以 0 結束時 make 以 0 結束，其餘以 2 結束；以同一個測試檔的「make release-status」（標記 `exit codes through make`）驗證
- [x] 1.3 An unanswered question is not an answer：`python3` 不存在或不能執行時說出這個原因並以 2 結束；以「python3 missing or not running, with a right answer from gh」（標記 `python3 missing or not running`）驗證
- [x] 1.4 `.build` 或 `.build/dist` 不能讀時說無法判斷並以 2 結束，不呼叫 `gh`；以「a .build/dist/ or .build/ that cannot be read」（標記 `directories without permission and a broken link`）驗證

## 2. 說明文字

- [x] 2.1 腳本開頭的說明與 Makefile 的註解寫明結束碼屬於腳本、make 一律以 2 結束；以內容審閱與 `make test-release` 驗證
