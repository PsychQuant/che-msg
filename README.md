# che-msg

Messaging MCP Servers — control Telegram and Slack (and more) through Claude.

Each MCP Server is an independent Swift Package. Pick the one that fits your use case.

## Claude Code plugins

This repository is also the `che-msg` Claude Code plugin marketplace:

```bash
claude plugin marketplace add PsychQuant/che-msg
claude plugin install che-telegram-mcp@che-msg    # both Telegram servers; binaries download on first use
claude plugin install che-slack-mcp@che-msg       # Slack as you, in every workspace you import
claude plugin install che-line-mcp@che-msg        # LINE on this Mac: saved chats, and a chat open in LINE; the binary downloads on first use
claude plugin install che-archive-lines@che-msg   # LINE macOS "Save chat" automation
claude plugin install che-archive-instagram@che-msg   # one Instagram conversation in Safari, saved as Markdown
```

See [plugins/che-telegram-mcp](plugins/che-telegram-mcp/), [plugins/che-slack-mcp](plugins/che-slack-mcp/), [plugins/che-line-mcp](plugins/che-line-mcp/), [plugins/che-archive-lines](plugins/che-archive-lines/) and [plugins/che-archive-instagram](plugins/che-archive-instagram/). che-archive-instagram is not an MCP server: it is a skill with a tool built from source, and it has only been run on synthetic pages, not on the real Instagram page. che-slack-mcp needs the `slack-all` CLI to import workspaces, which the plugin does not install: download it from the release (v0.12.0 or later) or build it from source; its README explains how and what the risks are. che-line-mcp needs macOS 15 or later, and a permission you give once for the tools that read LINE's windows; its README (in Traditional Chinese) explains how. che-telegram-mcp and che-archive-lines were published from psychquant-claude-plugins until che-telegram-mcp 1.4.1 and che-archive-lines 1.1.0; their READMEs give the switch-over steps.

## MCP Servers

[訊息 MCP 共用規格與 LINE 功能對照](docs/msg-mcp-protocal.md)說明各工具的資料來源、權限、失敗處理與驗收方式。

[下載訊息 MCP 功能比較表（CSV）](docs/msg-mcp-comparison.csv)可並排查看 Telegram 個人版、Telegram Bot、Slack 與 LINE 的函式、參數與限制。另見[跨平台工具命名建議](docs/msg-mcp-protocal.md#跨平台工具命名)。

| Server | Identity | Read Private Chats | Search History | Dependencies | Auth |
|--------|----------|-------------------|----------------|--------------|------|
| [che-telegram-bot-mcp](che-telegram-bot-mcp/) | Bot account | No | No | URLSession only | Bot token |
| [che-telegram-all-mcp](che-telegram-all-mcp/) | Personal account | Yes | Yes | TDLib (~300MB) | Phone + code |
| [che-slack-mcp](che-slack-mcp/) | Your Slack account, in every workspace you import | Yes (conversations you are in) | Yes | URLSession only | Browser session imported with `slack-all` |
| [che-line-mcp](che-line-mcp/) | LINE macOS 本機查詢與背景下載 | 可查匯出與已載入訊息 | 可搜尋已保存的片段 | Swift MCP SDK、SQLite | 不處理登入 |

LINE 的 [`--exports` 模式](che-line-mcp/README.md#從-mcp-下載聊天室)提供五項唯讀查詢和 `download_chat_history`。先用 `CheLineMCP --setup` 請求權限。要下載的聊天室先在 LINE 裡打開。傳入 `{"chat_title":"讀書會"}` 可指定完整名稱（只記得一部分時先用 `search_chat_list` 查）。程式不會自行切換聊天室。只擷取已載入的訊息，不會開啟儲存視窗。指定檔案或使用 `--exports --read-only` 只提供查詢。原生 Path 0 在這台 Mac 仍無法讀取對話。

[背景更新實驗](che-line-mcp/README.md#背景更新)透過獨立的 `line-background` 工具讀取已載入的訊息，查詢時使用 `--background`。已在 LINE 26.6.0 實測背景唯讀比對，能接上原始匯出檔並確認待新增紀錄。實機增量存檔與持續監看仍待驗證。

**Not sure which one to use?**

- **Bot MCP** — You have a Telegram bot and want Claude to send messages, manage groups, or respond to updates through it. Lightweight, no personal data access.
- **All MCP** — You want Claude to operate as *you* — read all your chats, search message history, manage contacts. Full Telegram client via TDLib.
- **Slack MCP** — You want Claude to read, search, send and archive Slack messages as *you*, in workspaces whose administrators have not approved a Slack app. It uses your signed-in browser session; see the [plugin README](plugins/che-slack-mcp/README.md#risks) for the risks.

## Quick Start

```bash
# Clone
git clone https://github.com/PsychQuant/che-msg.git
cd che-msg

# Build MCP Server
cd che-telegram-bot-mcp && swift build -c release

# Or build CLI tool
swift build -c release --product telegram-bot
.build/release/telegram-bot --help
```

See each server's README for installation and configuration details. Cutting a release of the binaries: [RELEASING.md](RELEASING.md).

## Structure

```
che-msg/
├── che-telegram-bot-mcp/           # Telegram Bot API
│   ├── TelegramBotAPI/             #   Pure HTTP client library
│   ├── CheTelegramBotMCP/          #   MCP Server (31 tools)
│   └── telegram-bot/               #   CLI tool (6 commands)
├── che-telegram-all-mcp/           # Telegram personal account via TDLib
│   ├── TelegramAllLib/             #   TDLib wrapper library
│   ├── CheTelegramAllMCP/          #   MCP Server (32 tools)
│   └── telegram-all/               #   CLI tool (10 commands)
├── che-slack-mcp/                  # Slack, signed in as you (browser session)
│   ├── SlackWebLib/                #   Slack Web API client (Foundation only)
│   ├── CheSlackMCPCore/            #   MCP tools, archive and files (11 tools)
│   ├── SlackAllCore/               #   Workspace import, status, remove
│   ├── CheSlackMCP/                #   MCP Server
│   └── slack-all/                  #   CLI tool (auth import / status / remove)
├── che-line-mcp/                   # LINE 背景下載、本機查詢與獨立匯出工具
├── .claude-plugin/marketplace.json # The che-msg plugin marketplace
├── plugins/                        # Claude Code plugins (che-telegram-mcp, che-slack-mcp, che-line-mcp, che-archive-lines, che-archive-instagram)
├── scripts/release/                # Release build: version check, signing, notarization
├── tests/                          # Plugin and release-tooling tests
└── ...                             # More messaging MCPs planned
```

## Roadmap

- [x] [LINE MCP](che-line-mcp/) 可查詢指定的 LINE 文字匯出檔
- [x] 在 LINE 26.6.0 驗證程式不操作滑鼠的單一聊天室匯出及本機查詢
- [x] 背景擷取與指定已打開的聊天室已通過合成資料測試
- [ ] 關閉 LINE 後的原生資料庫直讀仍待驗證
- [x] Slack MCP ([che-slack-mcp](che-slack-mcp/))
- [ ] Discord MCP

## License

MIT
