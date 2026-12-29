## Why

從 0.12.0 起，release 多了 `CheLineMCP`（#207）與 `slack-all`（#112）。`telegram-all-cli` 規格的範例還逐一列出四個 binary 與十二個檔案，已經和實際不符，而且每多一個 binary 就要再改一次。

## What Changes

- 「The files of a release」的範例改成不寫數字，也不逐一列出 binary：發行目錄正好是每一個發行的 binary、有 `mcpb` 目錄的套件各一個 bundle，以及每個檔案的 `.sha256`。
- 測試仍逐一比對檔名。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `telegram-all-cli`: 「The release carries the command-line tool」的範例

## Impact

- Affected specs: telegram-all-cli
- Affected code:
  - New: (none)
  - Modified: scripts/release/build-release.sh, tests/release/test-build-release.sh
  - Removed: (none)
