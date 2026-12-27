#!/bin/bash
# Builds the instagram-archive command from the source in this plugin, then runs it (PsychQuant/che-msg#129).
# There is no released binary. The build goes to ~/Library/Caches/che-archive-instagram/, because the
# plugin's own directory is managed by Claude Code. Arguments are passed on unchanged.
set -euo pipefail

fail() { echo "Error: $1" >&2; exit 1; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
package="$here/../instagram-archive"

[ "$(uname -s)" = Darwin ] || fail "這個工具只能在 macOS 上執行：它讀的是 Safari 的分頁。"
install_hint="請先安裝 Xcode 或 Command Line Tools（xcode-select --install），再執行一次。"
command -v swift >/dev/null 2>&1 || fail "找不到 swift。這個工具要從原始碼建置，$install_hint"
version=$(swift --version 2>/dev/null) || fail "swift 無法執行。$install_hint"
major=$(printf '%s\n' "$version" | sed -n 's/.*Swift version \([0-9][0-9]*\).*/\1/p' | sed -n 1p)
[ "${major:-0}" -ge 6 ] || fail "需要 Swift 6 以上（Xcode 16 以上），這裡的是：${version%%$'\n'*}"

# One directory per place the package is installed in: a new plugin version starts a new build.
key=$(printf '%s' "$here" | cksum | cut -d' ' -f1)
build="${INSTAGRAM_ARCHIVE_BUILD_DIR:-$HOME/Library/Caches/che-archive-instagram/$key}"
swift build -c release --package-path "$package" --scratch-path "$build" --product instagram-archive >&2 \
    || fail "instagram-archive 建置失敗，原因見上面 swift build 的訊息。"

export INSTAGRAM_ARCHIVE_PAGE_SCRIPT="$here/instagram-page.js"
exec "$build/release/instagram-archive" "$@"
