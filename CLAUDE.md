<!-- SPECTRA:START v1.0.1 -->

# Spectra Instructions

This project uses Spectra for Spec-Driven Development(SDD). Specs live in `openspec/specs/`, change proposals in `openspec/changes/`.

## Use `/spectra:*` skills when:

- A discussion needs structure before coding → `/spectra:discuss`
- User wants to plan, propose, or design a change → `/spectra:propose`
- Tasks are ready to implement → `/spectra:apply`
- There's an in-progress change to continue → `/spectra:ingest`
- User asks about specs or how something works → `/spectra:ask`
- Implementation is done → `/spectra:archive`

## Workflow

discuss? → propose → apply ⇄ ingest → archive

- `discuss` is optional — skip if requirements are clear
- Requirements change mid-work? Plan mode → `ingest` → resume `apply`

## Parked Changes

Changes can be parked（暫存）— temporarily moved out of `openspec/changes/`. Parked changes won't appear in `spectra list` but can be found with `spectra list --parked`. To restore: `spectra unpark <name>`. The `/spectra:apply` and `/spectra:ingest` skills handle parked changes automatically.

<!-- SPECTRA:END -->

# che-msg

即時通訊 MCP Server monorepo，同時是 Claude Code plugin marketplace `che-msg`。

## 結構

| 目錄 | 說明 | 底層 |
|------|------|------|
| `che-telegram-bot-mcp` | Telegram Bot API | Swift + MCP SDK |
| `che-telegram-all-mcp` | Telegram 個人帳號 (MTProto/TDLib) | Swift + TDLibKit |
| `che-slack-mcp` | Slack，以本人的瀏覽器 session（`xoxc` token + cookie `d`）連上每個匯入的 workspace；含 CLI `slack-all` | Swift + MCP SDK |
| `che-line-mcp` | LINE（Mac）：查詢存好的聊天文字檔，並擷取 LINE 已載入的訊息；不傳送訊息 | Swift + MCP SDK |
| `plugins/che-telegram-mcp` | Claude Code plugin：包上面兩個 Telegram MCP server（wrapper 從本 repo 的 release 下載 binary） | bash wrapper + skills |
| `plugins/che-slack-mcp` | Claude Code plugin：包 `CheSlackMCP`（server 名 `slack`；wrapper 從本 repo 的 release 下載 binary，不讀也不 export 憑證） | bash wrapper |
| `plugins/che-line-mcp` | Claude Code plugin：包 `CheLineMCP`（wrapper 以 `--exports` 啟動，從本 repo 的 release 下載 binary） | bash wrapper |
| `plugins/che-archive-lines` | Claude Code plugin：LINE macOS「儲存聊天」自動化 | bash + cliclick |
| `plugins/che-archive-instagram` | Claude Code plugin：把 Safari 裡一段 Instagram 對話存成 Markdown。頁面腳本是 JavaScript，經 `safari-browser js` 執行；其餘在 `instagram-archive/`（從原始碼建置，沒有 binary release）。只在合成頁面上測過（#129） | Swift + JavaScript + bash |
| `.claude-plugin/marketplace.json` | marketplace `che-msg`，用相對路徑列出上面的 plugin | — |
| `tests/` | plugin 的結構、wrapper、設定檔測試（`tests/che-telegram-mcp/`、`tests/che-slack-mcp/`、`tests/che-line-mcp/`、`tests/che-archive-lines/`、`tests/che-archive-instagram/`）；`tests/release/` 是發布腳本的測試，`tests/frontmatter-subset-fuzz/` 比對兩種 YAML 解析器，`tests/lib/` 是共用 helper | bash + python3 |
| `scripts/release/` | 發布腳本：版號一致性檢查、universal build、簽章與 notarize、打包（#40） | bash |
| `Makefile` | 發布入口：`check-build-versions`、`sign-check`、`release-signed`、`check-sha256`、`release-status`、`check-pins`、`check-versions`、`test-release`；`make help` 列出每個目標做什麼 | make |
| `RELEASING.md` | 發布 binary 的步驟與順序；只寫在那裡，這份檔案不重述 | — |

## 架構

Telegram 的兩個 MCP 都拆為三層，共用一個底層 library：

**bot-mcp**

| Target | 用途 | 依賴 |
|--------|------|------|
| `TelegramBotAPI` | 純 Telegram HTTP client | Foundation only |
| `CheTelegramBotMCP` | MCP Server entry point | TelegramBotAPI + MCP SDK |
| `telegram-bot` | CLI 工具 | TelegramBotAPI + ArgumentParser |

**all-mcp**

| Target | 用途 | 依賴 |
|--------|------|------|
| `TelegramAllLib` | TDLib wrapper（個人帳號） | TDLibKit + TDLibFramework |
| `CheTelegramAllMCP` | MCP Server entry point | TelegramAllLib + MCP SDK |
| `telegram-all` | CLI 工具 | TelegramAllLib + ArgumentParser |

**slack-mcp**（#99）

| Target | 用途 | 依賴 |
|--------|------|------|
| `SlackWebLib` | Slack Web API client、五類錯誤、pacing、Keychain 讀寫（經 `/usr/bin/security`） | Foundation only |
| `CheSlackMCPCore` | MCP 工具（9 個）、workspace 選擇、歸檔 | SlackWebLib + MCP SDK |
| `SlackAllCore` | 剪貼簿與桌面 app 匯入、status、remove | SlackWebLib |
| `CheSlackMCP` | MCP Server entry point；`--version` 在啟動 server 之前回答（#114） | CheSlackMCPCore |
| `slack-all` | CLI 工具（`auth import [--from-desktop]`、`auth status`、`auth remove`） | SlackAllCore + ArgumentParser |

憑證只在 Keychain（account `che-slack-mcp`，service `SLACK_WORKSPACES`、`SLACK_TOKEN_<TEAM_ID>`、`SLACK_COOKIE_<TEAM_ID>`）。用詞（workspace、conversation、session token）見 `openspec/LANGUAGE.md`。

## Claude Code plugins

che-telegram-mcp 與 che-archive-lines 原本在 PsychQuant/psychquant-claude-plugins，`06d073e` 時原樣搬進來（#42）。舊歷史留在那個 repo。che-slack-mcp 與 che-archive-instagram 從一開始就在這裡（#99、#129）。

- 安裝：`claude plugin marketplace add PsychQuant/che-msg`，再 `claude plugin install <plugin>@che-msg`
- 改版：`plugins/<name>/.claude-plugin/plugin.json` 與 `.claude-plugin/marketplace.json` 的 `version` 一起改，CHANGELOG 同步；che-telegram-mcp 還要改 README 的 "Plugin version"，CHANGELOG 的 `## [P]` 段要寫出它 pin 的 binary 版本（`check-versions.sh` 會查，見 `RELEASING.md`）。che-slack-mcp 與 che-line-mcp 的 plugin 版號各自獨立，`check-versions.sh` 查 plugin.json 與 marketplace 一致，以及 CHANGELOG 那一段有寫出 pin 的 binary 版本（#114、#164、#207）
- binary 版本：wrapper 用 `DESIRED_VERSION` pin 本 repo 的 release（Telegram 目前 0.11.0）。`scripts/release/check-versions.sh` 從這一行讀 pin（找「目前」接一個半形空格再接數字的地方），所以這句的寫法要保留，這份檔案的其他地方也不要出現「目前」加空格再接數字
- 發新 binary 時，每支 wrapper 的 pin 都在 build **之後**才改，因為 sha256 pin 只能從 build 產物來（#50、#107）；GitHub release 先存在，pin 才用 merge commit 進 `main`。改哪些檔案、什麼順序、哪個 make 目標檢查什麼，見 `RELEASING.md`
- che-slack-mcp 的 wrapper pin 0.11.0，只下載這個 tag 的 asset `CheSlackMCP`（不退回 `releases/latest`），sha256 等於 `SHA256_PIN` 才安裝（#107）。`plugins/che-slack-mcp/lib/` 是 `plugins/che-telegram-mcp/lib/` 的逐位元組副本，改一邊就把檔案複製到另一邊（結構測試 (a2) 把關）。pin 必須等於 `CheSlackMCPServer.version` 與 `slack-all` 的 `version`（結構測試 (b2) 把關）；發版時 pin 在 build 之後才跟上，這段期間 (b2) 會失敗。`CheSlackMCP` 跟 Telegram 的兩支 binary 同一個 release、同一個版號，`check-versions.sh` 要求這些 pin 等於 Telegram 的 binary 版本（#114）。`slack-all` 也在同一個 release（#112），不經 wrapper 下載；plugin README 教使用者自己下載並核對 sha256，那兩個網址的版本 `check-versions.sh` 也會查
- `CheLineMCP` 也跟它們同一個 release、同一個版號（`LineServer.version`），che-line-mcp 的 wrapper 與 `lib/` 照 che-slack-mcp 的同一套規則（#207）。沒有 `.mcpb`；`line-capture` 與 `line-background` 不放進 release。編譯需要 macOS 27.3 的 SDK
- 結構測試的 check (j) 把關使用者會被導向哪個 marketplace，規則在 `tests/lib/install_refs.py`。它防的是不小心留下的舊引用，不防蓄意規避（能改 README 的人也能改這支測試）：
  - plugin 目錄內除最上層 CHANGELOG.md 以外的所有檔案、根 README.md、`.claude-plugin/marketplace.json` 裡，舊 marketplace 名稱只能出現在三種地方：uninstall 那一行的 install id、舊 repo 某個 issue／PR 的連結（`/issues/<n>`、`/pull/<n>`，不接受 `Owner/repo#N` 簡寫）、一般字詞。其他形式（`owner/舊名`，例如 `GITHUB_REPO`、`marketplace add` 的參數、plugin 的 `source`，以及任何指進舊 repo 的連結）都算錯
  - plugin README 的 `<plugin>@X` 都要是 `@che-msg`（uninstall 那行除外），而且至少要有一次 `install <plugin>@che-msg` 和一次 `marketplace add …/che-msg`。這兩項是「至少出現一次」，不擋另外再寫一行指向第三個 marketplace 的 `marketplace add`
  - `bin/` 裡的 wrapper 要有 `docsUrl`（telegram 與 slack），每個 `docsUrl` 都必須是同一個檔案 `GITHUB_REPO` 底下的 README 網址，anchor 要對得到標題
  - 讀不到、不是一般檔案、超過 2 MB 的檔案，以及指向目錄的 symlink、列不出內容的目錄，都會被回報，不會被略過
  - 散文能不能誤導人，這個檢查判斷不了；docstring 的 Not checked 列出所有沒檢查的項目
- plugin 再搬家時，把它離開的 marketplace 名稱加進 `tests/lib/install_refs.py` 的 `FORMER`
- che-slack-mcp 的 README 給的權限規則名是 `mcp__plugin_che-slack-mcp_slack__<tool>`，`slack` 來自 `.mcp.json` 的 server 名；改 server 名會讓那些規則失效，結構測試 (b)(e) 會擋。免確認表永遠不放 `send_message` 與 `archive_conversation_to_markdown`

## 開發

每個 MCP 都是獨立的 Swift Package，各自有 `Package.swift`。

```bash
# bot-mcp
cd che-telegram-bot-mcp && swift build -c release
swift build -c release --product telegram-bot

# all-mcp
cd che-telegram-all-mcp && swift build -c release
swift build -c release --product telegram-all

# slack-mcp（需要 Swift 6 toolchain；一次 build 出 CheSlackMCP 與 slack-all）
cd che-slack-mcp && swift build -c release
```

## 測試

開 PR 與推到 `main` 時，`.github/workflows/tests.yml` 會在 GitHub 的 Mac 上建置四個 Swift 套件，並跑下列測試（`E2ETests` 與 frontmatter 的 fuzz 除外）。只改到 `docs/`、`openspec/changes`、`openspec/specs`、`AGENTS.md` 或 `LICENSE` 時不啟動。GitHub 用的是 macOS 內建的 bash 3.2，shell 測試要在它上面跑得過。

```bash
# Unit tests（離線）
swift test --skip E2ETests

# E2E tests（需要真實 Telegram 認證）
export TELEGRAM_API_ID=... TELEGRAM_API_HASH=...
swift test --filter E2ETests
```

注意：TDLib receive loop 是 process-global，all-mcp 的 unit tests 和 E2E tests 必須分開跑。

slack-mcp 的測試全部離線（假的傳輸層、暫存 keychain 檔案、合成的桌面 app fixture）：

```bash
cd che-slack-mcp && swift test
```

che-archive-instagram 的測試也全部離線：頁面腳本在 JavaScriptCore 裡的合成頁面上執行，`safari-browser` 是假的，不開瀏覽器：

```bash
swift test --package-path plugins/che-archive-instagram/instagram-archive
```

line-mcp 的測試不操作 LINE；需要 macOS 27.3 的 SDK：

```bash
cd che-line-mcp && swift test
```

Plugin 測試（repo 根目錄執行，需要 python3 + PyYAML；全部用 scratch 目錄與 stub，不會點擊滑鼠、不會碰真的 TDLib lock）：

```bash
for t in tests/che-telegram-mcp/*.sh tests/che-slack-mcp/*.sh tests/che-line-mcp/*.sh tests/che-archive-lines/*.sh tests/che-archive-instagram/*.sh; do bash "$t" >/dev/null || echo "FAIL: $t"; done
claude plugin validate . && claude plugin validate plugins/che-telegram-mcp && claude plugin validate plugins/che-slack-mcp && claude plugin validate plugins/che-line-mcp && claude plugin validate plugins/che-archive-lines && claude plugin validate plugins/che-archive-instagram
bash tests/frontmatter-subset-fuzz/run.sh   # 另需 bun：比對 PyYAML 與 Bun.YAML 對 frontmatter 的讀法
```

發布腳本的測試（離線，build 與簽章工具都是假的，不會簽章也不會上傳）：

```bash
make test-release            # 跑 tests/release/ 的四組，遇到第一組失敗就停
```

## 發布

照 `RELEASING.md` 的 Steps 從頭做到尾。順序、環境變數與每一步的檢查只寫在那裡，這裡不寫摘要：以前的摘要沒有跟著 #50 改，和 `RELEASING.md` 說的順序相反（#93）。

## all-mcp 認證流程（一次性）

```bash
telegram-all auth-phone +886912345678
telegram-all auth-code 12345
telegram-all auth-status   # 應顯示 "Authenticated ✓"
```

## 未來擴展

- `che-archive-lines` 仍是純腳本自動化，沒有用到 `che-line-mcp`（見 #41）
- Discord 等即時通訊整合
- che-telegram-all-mcp 簡化：以讀取 local 對話記錄為主
