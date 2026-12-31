#!/bin/bash
# Wrapper for che-line-mcp (LINE on this Mac: saved chats, and the messages a
# chat already open in LINE has loaded).
#
# It starts CheLineMCP with --exports. It never opens LINE and never asks for a
# permission: `CheLineMCP --setup`, run in a terminal, does that (see the
# plugin README).
#
# Which binary, in this order (PsychQuant/che-msg#207):
# 1. CHE_LINE_MCP_BINARY, an absolute path. Nothing is downloaded then.
# 2. server/CheLineMCP inside the plugin (the local package). Nothing is
#    downloaded then.
# 3. ~/bin/CheLineMCP, which this wrapper installs. ~/bin/.CheLineMCP.version
#    records its version. When it is older than DESIRED_VERSION below, or its
#    record is missing or not x.y.z, that release's asset is downloaded; a
#    newer one is kept.
# 4. A build in another place (see the loop below), never replaced. When it is
#    older than DESIRED_VERSION by what it reports for --version, the pinned
#    release's asset is downloaded into ~/bin, which comes first at the next
#    start.
# 5. With none of these, the pinned release's asset is downloaded.
# On macOS 14 or earlier nothing is started or downloaded: no CheLineMCP runs
# there.
# The download (lib/download.sh, the same file as che-telegram-mcp's) runs in
# the background, never on the startup path; it is resumed when a transfer is
# cut off; one runs at a time; and it is installed only if its sha256 matches
# the pin.

BINARY_NAME="CheLineMCP"
GITHUB_REPO="PsychQuant/che-msg"
INSTALL_DIR="$HOME/bin"
INSTALLED_BINARY="$INSTALL_DIR/$BINARY_NAME"
VERSION_FILE="$INSTALL_DIR/.${BINARY_NAME}.version"
DESIRED_VERSION="0.13.0"
# The sha256 of the v$DESIRED_VERSION release asset, and the version it was
# taken from. A download is installed only if its sha256 equals SHA256_PIN; the
# pin counts only while SHA256_PIN_VERSION equals DESIRED_VERSION. A release
# sets all three after its build (RELEASING.md). With no pin that counts,
# nothing is downloaded: the digest GitHub lists next to an asset would match a
# replaced asset too.
SHA256_PIN_VERSION="0.13.0"
SHA256_PIN="fcff0ce238c5b54e9be515396df748681a27c6d99251610bff597c390a388313"
# The pinned release only, never releases/latest: a pin could not match it.
DOWNLOAD_URL="https://github.com/$GITHUB_REPO/releases/download/v$DESIRED_VERSION/$BINARY_NAME"

if [[ $# -ne 0 ]]; then
    echo "$BINARY_NAME: ERROR — this wrapper always starts the server with --exports and takes no arguments; run ~/bin/$BINARY_NAME itself for --setup or --check-accessibility" >&2
    exit 64
fi

# When the wrapper stops before starting the server, Claude Code shows only a
# generic "-32000 Server error". So it writes the reason to stderr and answers
# the pending initialize request with a JSON-RPC 2.0 error (#31; whether /mcp
# shows it depends on the Claude Code build, #59). $1 MUST NOT contain double
# quotes or backslashes (callers build it from fixed literals, version numbers
# and download_failure's phrases), so the JSON needs no escaping.
fail_startup() {
    local message="$1"
    REQUEST_ID=null
    # A first message that is not an initialize request is answered (or, a
    # notification, left unanswered) there, and the wrapper exits
    # (lib/startup-error.sh, PsychQuant/che-msg#59).
    declare -F read_first_request >/dev/null && read_first_request
    # The URL is an argument: in the format its percent signs would be read as
    # conversions.
    printf '{"jsonrpc":"2.0","id":%s,"error":{"code":-32000,"message":"%s","data":{%s}}}\n' "$REQUEST_ID" "$message" \
        '"docsUrl":"https://github.com/PsychQuant/che-msg/blob/main/plugins/che-line-mcp/README.md#line-%E6%B2%92%E6%9C%89%E5%95%9F%E5%8B%95%E6%99%82"'
    exit 1
}

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd -P)"

# Every CheLineMCP, a build of one's own included, needs macOS 15
# (che-line-mcp/Package.swift). A version that cannot be read stops nothing.
OS_MAJOR=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
if [[ "$OS_MAJOR" =~ ^[0-9]+$ ]] && (( OS_MAJOR < 15 )); then
    PROBLEM="$BINARY_NAME needs macOS 15 or later, and this Mac has macOS $OS_MAJOR"
    echo "$BINARY_NAME: ERROR — $PROBLEM; nothing was started or downloaded" >&2
    source "$PLUGIN_ROOT/lib/startup-error.sh" 2>/dev/null   # without it the answer's id is null
    fail_startup "$PROBLEM, so nothing was started or downloaded. Update macOS, or remove the che-line-mcp plugin."
fi

# --- 1. and 2.: a binary the user or the package chose, started as it is ---
# Before lib/ is read: neither needs it.
startable() { [[ "$1" == /* && -f "$1" && -x "$1" ]]; }
if [[ -n "${CHE_LINE_MCP_BINARY:-}" ]]; then
    startable "$CHE_LINE_MCP_BINARY" && exec "$CHE_LINE_MCP_BINARY" --exports
elif startable "$PLUGIN_ROOT/server/$BINARY_NAME"; then
    exec "$PLUGIN_ROOT/server/$BINARY_NAME" --exports
fi

# lib/startup-error.sh reads the client's first request for fail_startup;
# lib/download.sh downloads and installs the binary. Both are byte-identical
# copies of che-telegram-mcp's.
DOWNLOAD_PLUGIN="che-line-mcp"   # names lib/download.sh's files, messages and wait variable
if [[ -z "$PLUGIN_ROOT" ]] || ! source "$PLUGIN_ROOT/lib/startup-error.sh" || ! source "$PLUGIN_ROOT/lib/download.sh"; then
    echo "$BINARY_NAME: ERROR — the plugin's lib/ files cannot be read; reinstall the che-line-mcp plugin" >&2
    fail_startup "The che-line-mcp plugin is incomplete: its lib/startup-error.sh or lib/download.sh cannot be read. Reinstall the plugin, then reconnect with /mcp."
fi

# Another binary is not started in its place: the user asked for this one.
if [[ -n "${CHE_LINE_MCP_BINARY:-}" ]]; then
    echo "$BINARY_NAME: ERROR — CHE_LINE_MCP_BINARY is not the absolute path of an executable file: $CHE_LINE_MCP_BINARY" >&2
    fail_startup "CHE_LINE_MCP_BINARY is not the absolute path of an executable file, so nothing was started. Correct or remove it, then restart Claude Code."
fi

# --- 3. and 4.: the copy this wrapper installs, then builds in other places ---
# The build of the repository this plugin lies in counts only when that is the
# che-msg repository, not when the plugin runs from Claude Code's cache.
LOCATIONS=("$INSTALLED_BINARY")
[[ -f "$PLUGIN_ROOT/../../.claude-plugin/marketplace.json" ]] &&
    LOCATIONS+=("$PLUGIN_ROOT/../../che-line-mcp/.build/release/$BINARY_NAME")
LOCATIONS+=("/usr/local/bin/$BINARY_NAME" "$HOME/.local/bin/$BINARY_NAME" "$HOME/Developer/che-msg/che-line-mcp/.build/release/$BINARY_NAME")
BINARY=""
for loc in "${LOCATIONS[@]}"; do
    startable "$loc" && BINARY="$loc" && break
done

# probe_version <binary>: the x.y.z the binary reports for --version, or
# nothing: also when it reports another form (0.6.0-dev) or takes longer than
# 3 seconds. It gets no stdin, so the client's first request stays unread.
probe_version() {
    local out pid
    out=$(mktemp "${TMPDIR:-/tmp}/che-line-mcp-version-XXXXXX") || return 0
    "$1" --version </dev/null >"$out" 2>/dev/null &
    pid=$!
    for _ in $(seq 1 30); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    sed -n 's/^che-line-mcp \([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$/\1/p' "$out" | head -1
    rm -f "$out"
}

NEED_DOWNLOAD=false
REASON=""
RUNNING="the installed binary"
INSTALLED_VERSION=$(read_version_record "$VERSION_FILE")

if [[ -z "$BINARY" ]]; then
    NEED_DOWNLOAD=true
    REASON="binary not installed"
elif [[ "$BINARY" == "$INSTALLED_BINARY" ]] && ! version_at_least "$INSTALLED_VERSION" "$DESIRED_VERSION"; then
    # Only the copy in ~/bin is upgraded; other locations are left alone.
    NEED_DOWNLOAD=true
    if [[ "$INSTALLED_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        REASON="plugin wants v${DESIRED_VERSION}, installed is v${INSTALLED_VERSION}"
    else
        REASON="plugin wants v${DESIRED_VERSION}, and the version record is missing or not x.y.z"
    fi
elif [[ "$BINARY" != "$INSTALLED_BINARY" ]]; then
    # A build in another place has no record, so it is asked. It stays where
    # it is; the version downloaded goes into ~/bin.
    BUILD_VERSION=$(probe_version "$BINARY")
    if ! version_at_least "$BUILD_VERSION" "$DESIRED_VERSION"; then
        NEED_DOWNLOAD=true
        RUNNING="$BINARY"
        REASON="plugin wants v${DESIRED_VERSION}, and $BINARY reports ${BUILD_VERSION:+v}${BUILD_VERSION:-no x.y.z version}"
    fi
fi

# A directory in the binary's place is executable to a test -x, so the download
# would take it for an installed binary. It is not this wrapper's to remove.
if $NEED_DOWNLOAD && [[ -e "$INSTALLED_BINARY" && ! -f "$INSTALLED_BINARY" ]]; then
    PROBLEM="~/bin/$BINARY_NAME is not a file (a directory, for example), so v$DESIRED_VERSION cannot be installed there"
    if [[ -z "$BINARY" ]]; then
        echo "$BINARY_NAME: ERROR — $PROBLEM; move it away and reconnect" >&2
        fail_startup "$PROBLEM. Move it away, then reconnect with /mcp."
    fi
    echo "$BINARY_NAME: $REASON — nothing is downloaded: $PROBLEM; running $RUNNING" >&2
    NEED_DOWNLOAD=false
fi

# An installed binary is started at once; the version downloaded is used from
# the first start after it is installed. With none, the wrapper waits
# FIRST_INSTALL_WAIT seconds for the download, then answers initialize with
# what is happening; the download goes on.
FIRST_INSTALL_WAIT=$(install_wait_seconds 3)   # CHE_LINE_MCP_INSTALL_WAIT overrides
if $NEED_DOWNLOAD; then
    DOWNLOAD_STARTED=true
    download_start "$BINARY_NAME" "$DESIRED_VERSION" "$DOWNLOAD_URL" "$INSTALL_DIR" \
        "$SHA256_PIN_VERSION" "$SHA256_PIN" || DOWNLOAD_STARTED=false
    if $DOWNLOAD_STARTED; then
        echo "$BINARY_NAME: $REASON — downloading v$DESIRED_VERSION from $GITHUB_REPO in the background (log: ~/bin/$DOWNLOAD_STAGE_NAME/$BINARY_NAME.log)" >&2
    else
        echo "$BINARY_NAME: $REASON — v$DESIRED_VERSION is not downloaded: $(download_failure "$DOWNLOAD_START_STATUS" "$DESIRED_VERSION")" >&2
    fi
    if [[ -n "$BINARY" ]]; then
        if $DOWNLOAD_STARTED; then
            echo "$BINARY_NAME: running $RUNNING meanwhile; the first start after the download uses v$DESIRED_VERSION" >&2
        else
            echo "$BINARY_NAME: running $RUNNING" >&2
        fi
    else
        download_wait "$BINARY_NAME" "$DESIRED_VERSION" "$INSTALL_DIR" "$FIRST_INSTALL_WAIT"
        case "$DOWNLOAD_STATE" in
            installed)
                BINARY="$INSTALLED_BINARY" ;;
            running)
                PROBLEM="it is downloading in the background$(download_progress "$BINARY_NAME" "$DESIRED_VERSION" "$INSTALL_DIR")"
                echo "$BINARY_NAME: v$DESIRED_VERSION is not installed yet: $PROBLEM." >&2
                fail_startup "CheLineMCP v$DESIRED_VERSION is not installed yet: $PROBLEM. Reconnect with /mcp in a minute, once it has finished; the download goes on after this message and resumes if it is interrupted." ;;
            *)
                PROBLEM=$(download_failure "$DOWNLOAD_STATUS" "$DESIRED_VERSION")
                echo "$BINARY_NAME: ERROR — v$DESIRED_VERSION not installed: $PROBLEM." >&2
                download_manual_hint "$BINARY_NAME" "$DESIRED_VERSION" "$DOWNLOAD_URL" "$SHA256_PIN_VERSION" "$SHA256_PIN"
                echo "  Or build it from source:" >&2
                echo "    git clone https://github.com/$GITHUB_REPO.git ~/Developer/che-msg" >&2
                echo "    cd ~/Developer/che-msg/che-line-mcp && swift build -c release" >&2
                fail_startup "CheLineMCP v$DESIRED_VERSION could not be installed: $PROBLEM. Reconnect with /mcp to try again, or install or build it by hand as the che-line-mcp README describes." ;;
        esac
    fi
fi

# The wrapper becomes the server; stdin, stdout and the environment pass
# through unchanged.
exec "$BINARY" --exports
