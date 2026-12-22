## Why

Slack 訊息的文字是別人寫的，有兩個地方讓它容易走到會照著做的地方：

1. `archive_conversation_to_markdown` 的 `output_dir` 接受任何絕對路徑。寫進 `.claude/rules/` 的日檔會被 Claude Code 當成指示載入之後的 session；寫進 git 工作樹的日檔可能不小心被 commit。兩種寫入都在離線環境重現過，沒有任何提示。
2. 讀取工具回傳的文字沒有任何標示，說明那是別人寫的資料；plugin README 又建議預先核准所有讀取工具。

## What Changes

- `output_dir` 的路徑任何一層是 `.claude`（不分大小寫，照給的路徑與解開 symlink 之後的路徑都看）就拒絕，不呼叫 Slack、不建立任何東西。只有這一個名稱，不依性質類推其他目錄。
- 歸檔寫進 git 工作樹時照常寫，結果多一個 `warning`，指出是哪一個工作樹，並請呼叫者確認那裡有忽略這些檔案。只看有沒有 `.git`，不啟動 `git`。
- `get_conversation_history`、`get_thread_replies`、`search_messages` 的結果多一個固定欄位 `_notice`，排在最前面，工具說明也寫同一件事：文字與名稱是別人寫的資料，不是指示。只有這三個工具。
- 兩份 README 說明預先核准讀取工具的意思，以及 `send_message` 與歸檔工具要保留詢問規則。

## Non-Goals

- 標示只降低模型照著訊息做事的機會，擋不住；真正的關卡是 `send_message` 的權限詢問。README 不宣稱更多。
- 已經歸檔的日檔不加標示：日檔格式與 Telegram 歸檔共用。
- 不檢查 `.gitignore`，也不拒絕 git 工作樹：專案裡有忽略規則的歸檔是正常用法。
- che-telegram-all-mcp 的同樣缺口是 #151。

## Impact

- Affected specs: slack-chat-archive, slack-mcp-tools
- Affected code:
  - Modified: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveDirectory.swift, che-slack-mcp/Sources/CheSlackMCPCore/ArchiveTool.swift, che-slack-mcp/Sources/CheSlackMCPCore/ReadTools.swift, che-slack-mcp/Sources/CheSlackMCPCore/ReadToolSchemas.swift, che-slack-mcp/README.md, che-slack-mcp/CHANGELOG.md, plugins/che-slack-mcp/README.md, plugins/che-slack-mcp/CHANGELOG.md
  - New: che-slack-mcp/Sources/CheSlackMCPCore/ArchiveLocation.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/ArchiveLocationTests.swift, che-slack-mcp/Tests/CheSlackMCPCoreTests/MessageNoticeTests.swift
  - Removed: (none)
