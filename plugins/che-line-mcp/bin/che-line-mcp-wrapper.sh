#!/bin/bash
# Start the local release. Never fetch code, request permissions or open LINE.
set -eu
if [ "$#" -ne 0 ]; then
    printf '%s\n' '此外掛固定以 --exports 啟動，不接受額外參數。' >&2
    exit 64
fi

plugin_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
repo_binary="$plugin_root/../../che-line-mcp/.build/release/CheLineMCP"
packaged="$plugin_root/server/CheLineMCP"
DESIRED_VERSION="0.6.0-dev"
if [ -n "${CHE_LINE_MCP_BINARY:-}" ]; then
    executable=$CHE_LINE_MCP_BINARY
elif [ -x "$packaged" ]; then
    executable=$packaged
elif [ -f "$plugin_root/../../.claude-plugin/marketplace.json" ] && [ -x "$repo_binary" ]; then
    executable=$repo_binary
else
    executable="${HOME:?}/.local/bin/CheLineMCP"
fi
if [[ "$executable" != /* || ! -f "$executable" || ! -x "$executable" ]]; then
    printf '%s\n' '找不到 CheLineMCP。請在 che-line-mcp 目錄執行 swift build -c release，或以 CHE_LINE_MCP_BINARY 指定執行檔的絕對路徑。' >&2
    exit 69
fi
if [ "$("$executable" --version)" != "che-line-mcp $DESIRED_VERSION" ]; then
    printf 'CheLineMCP 版本不符。請使用 %s。\n' "$DESIRED_VERSION" >&2
    exit 69
fi
exec "$executable" --exports
