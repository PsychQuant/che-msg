#!/bin/bash
# Wrapper for che-slack-mcp (Slack, signed in as you with a browser session).
#
# This wrapper reads no credential and exports none. CheSlackMCP reads each
# workspace's session from the macOS Keychain itself, on every tool call, so
# no token or cookie passes through this script, the environment or the
# command line. Workspaces are imported in a terminal with `slack-all auth
# import` (see the plugin README).
#
# Auto-upgrade, as in che-telegram-mcp:
# - DESIRED_VERSION below pins the binary version this plugin expects.
# - ~/bin/.CheSlackMCP.version records what the wrapper installed.
# - With no binary installed, or when the one in ~/bin is older than the
#   pinned version (or its record is missing or not x.y.z), it downloads that
#   release's asset (lib/download.sh, the same file as che-telegram-mcp's): in
#   the background, never on the startup path; resumed when a transfer is cut
#   off; one download at a time; and installed only if its sha256 matches the
#   pin (PsychQuant/che-msg#107).
# - A binary newer than the pin is kept, so a session that still runs an older
#   plugin does not put its version back (PsychQuant/che-msg#149).
# - Builds under $HOME/Developer/... are never replaced.

BINARY_NAME="CheSlackMCP"
GITHUB_REPO="PsychQuant/che-msg"
INSTALL_DIR="$HOME/bin"
INSTALLED_BINARY="$INSTALL_DIR/$BINARY_NAME"
VERSION_FILE="$INSTALL_DIR/.${BINARY_NAME}.version"
DESIRED_VERSION="0.11.0"
# The sha256 of the v$DESIRED_VERSION release asset, and the version it was
# taken from. A download is installed only if its sha256 equals SHA256_PIN; the
# pin counts only while SHA256_PIN_VERSION equals DESIRED_VERSION. A release
# sets all three after its build, from .build/dist/v<version>/CheSlackMCP.sha256
# (RELEASING.md step 8). With no pin that counts, nothing is downloaded: the
# digest GitHub lists next to an asset would match a replaced asset too.
SHA256_PIN_VERSION="0.11.0"
SHA256_PIN="93a14e63e2c760d6c09604377d7574f36fd0e8d4c90a6d38bc8f7f1ed149da19"
# 0.11.0 and later need macOS 15; 0.10.0 is the last version for macOS 13 and 14.
OS_MAJOR=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
if [[ "$OS_MAJOR" =~ ^[0-9]+$ ]] && (( OS_MAJOR < 15 )); then
    DESIRED_VERSION="0.10.0"
    SHA256_PIN_VERSION="0.10.0"
    SHA256_PIN="c9661811d3e11800fb3a060146ca6e97c3bec167c4d77ef937ecce9c3cc6f1f6"
fi
# The pinned release only, never releases/latest: a pin could not match it.
DOWNLOAD_URL="https://github.com/$GITHUB_REPO/releases/download/v$DESIRED_VERSION/$BINARY_NAME"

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
    printf '{"jsonrpc":"2.0","id":%s,"error":{"code":-32000,"message":"%s","data":{"docsUrl":"https://github.com/PsychQuant/che-msg/blob/main/plugins/che-slack-mcp/README.md#when-slack-does-not-start"}}}\n' \
        "$REQUEST_ID" "$message"
    exit 1
}

# lib/startup-error.sh reads the client's first request for fail_startup;
# lib/download.sh downloads and installs the binary. Both are byte-identical
# copies of che-telegram-mcp's (PsychQuant/che-msg#107).
PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)"
DOWNLOAD_PLUGIN="che-slack-mcp"   # names lib/download.sh's files, messages and wait variable
if [[ -z "$PLUGIN_ROOT" ]] || ! source "$PLUGIN_ROOT/lib/startup-error.sh" || ! source "$PLUGIN_ROOT/lib/download.sh"; then
    echo "$BINARY_NAME: ERROR — the plugin's lib/ files cannot be read; reinstall the che-slack-mcp plugin" >&2
    fail_startup "The che-slack-mcp plugin is incomplete: its lib/startup-error.sh or lib/download.sh cannot be read. Reinstall the plugin, then reconnect with /mcp."
fi

# What wrappers up to plugin 0.1.1 leave in ~/bin when they are killed: an
# install lock, a directory holding at most the file pid, also under the name
# it had while it was taken over; and a download, CheSlackMCP. plus six
# letters or digits, of mode 600 until it was complete. Those wrappers waited
# under five minutes, so an hour without a change means that no session that
# still runs one is using it. Anything that does not fit is not theirs to
# judge and stays. This never stops a start.
remove_old_leftovers() {
    local f
    for f in "$INSTALL_DIR/.$BINARY_NAME.lock" "$INSTALL_DIR/.$BINARY_NAME.lock.stale."*; do
        [[ -d "$f" && ! -L "$f" && -n "$(find "$f" -maxdepth 0 -mmin +60 2>/dev/null)" ]] || continue
        rm -f "$f/pid" 2>/dev/null
        rmdir "$f" 2>/dev/null
    done
    for f in "$INSTALLED_BINARY."??????; do
        [[ "${f##*.}" =~ ^[A-Za-z0-9]{6}$ && -f "$f" && ! -L "$f" && -O "$f" ]] || continue
        [[ -n "$(find "$f" -maxdepth 0 -perm 600 -mmin +60 2>/dev/null)" ]] && rm -f "$f" 2>/dev/null
    done
    return 0
}
remove_old_leftovers

# Find the binary: the copy this wrapper installs first, then source builds.
BINARY=""
for loc in "$INSTALLED_BINARY" "/usr/local/bin/$BINARY_NAME" "$HOME/.local/bin/$BINARY_NAME" "$HOME/Developer/che-msg/che-slack-mcp/.build/release/$BINARY_NAME"; do
    [[ -x "$loc" ]] && BINARY="$loc" && break
done

NEED_DOWNLOAD=false
REASON=""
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
fi

# An installed binary is started at once; the version downloaded is used from
# the first start after it is installed. With none, the wrapper waits
# FIRST_INSTALL_WAIT seconds for the download, then answers initialize with
# what is happening; the download goes on.
DOWNLOAD_SIZE="about 13 MB"   # told to the user on a first install
FIRST_INSTALL_WAIT=$(install_wait_seconds 3)   # CHE_SLACK_MCP_INSTALL_WAIT overrides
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
            echo "$BINARY_NAME: running the installed binary meanwhile; the first start after the download uses v$DESIRED_VERSION" >&2
        else
            echo "$BINARY_NAME: running the installed binary" >&2
        fi
    else
        download_wait "$BINARY_NAME" "$DESIRED_VERSION" "$INSTALL_DIR" "$FIRST_INSTALL_WAIT"
        case "$DOWNLOAD_STATE" in
            installed)
                BINARY="$INSTALLED_BINARY" ;;
            running)
                PROBLEM="it is downloading in the background ($DOWNLOAD_SIZE$(download_progress "$BINARY_NAME" "$DESIRED_VERSION" "$INSTALL_DIR"))"
                echo "$BINARY_NAME: v$DESIRED_VERSION is not installed yet: $PROBLEM." >&2
                fail_startup "CheSlackMCP v$DESIRED_VERSION is not installed yet: $PROBLEM. Reconnect with /mcp in a minute, once it has finished; the download goes on after this message and resumes if it is interrupted." ;;
            *)
                PROBLEM=$(download_failure "$DOWNLOAD_STATUS" "$DESIRED_VERSION")
                echo "$BINARY_NAME: ERROR — v$DESIRED_VERSION not installed: $PROBLEM." >&2
                download_manual_hint "$BINARY_NAME" "$DESIRED_VERSION" "$DOWNLOAD_URL" "$SHA256_PIN_VERSION" "$SHA256_PIN"
                echo "  Or build it from source:" >&2
                echo "    git clone https://github.com/$GITHUB_REPO.git ~/Developer/che-msg" >&2
                echo "    cd ~/Developer/che-msg/che-slack-mcp && swift build -c release" >&2
                fail_startup "CheSlackMCP v$DESIRED_VERSION could not be installed: $PROBLEM. Reconnect with /mcp to try again, or install or build it by hand as the che-slack-mcp README describes." ;;
        esac
    fi
fi

# --- Start the server ---
# The Slack Web API is stateless HTTP and the server holds no local lock that
# outlives it, so the wrapper simply becomes the binary; stdin, stdout and the
# environment (including SLACK_MCP_MIN_INTERVAL_MS and
# SLACK_MCP_MAX_CONCURRENCY) pass through unchanged.
exec "$BINARY" "$@"
