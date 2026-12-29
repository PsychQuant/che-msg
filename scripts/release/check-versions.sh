#!/bin/bash
# Refuse a release whose version is not the same in every place that pins it
# (PsychQuant/che-msg#40, #114). v0.6.0 shipped a bot that still reported 0.1.0
# because nothing checked this.
#
# The binary version comes from CLIBootstrap.swift (or --expect) and is the
# version of every server (CheTelegramAllMCP, CheTelegramBotMCP, CheSlackMCP,
# CheLineMCP); the che-telegram-mcp plugin version from
# plugins/che-telegram-mcp/.claude-plugin/plugin.json (or --expect-plugin).
# The che-slack-mcp and che-line-mcp plugins each have a version of their own:
# plugin.json and the marketplace entry have to agree, and the section of that
# version in the plugin's CHANGELOG has to name the binary version it pins, as
# the che-telegram-mcp plugin's does (#164): a new pin reaches installed users
# only with a new plugin version. The places checked are exactly the ones below. A
# version written anywhere else is not a pin and is not checked: a feature's
# minimum version ("Needs … 0.8.0 or later" in the plugin README), the versions
# in the prose of the Slack and LINE plugin READMEs, and the history in a CHANGELOG stay as
# they are.
#
# Each wrapper also pins the sha256 of its binary (PsychQuant/che-msg#50, #107,
# #207): SHA256_PIN_VERSION, which must be X, and SHA256_PIN, 64 lowercase hex
# digits, equal to .build/dist/vX/<Binary>.sha256 when that file exists. A wrapper
# without a pin for its version downloads nothing. --require-sha256 also
# requires that file, to compare with.
#
# The pins can only come from the release build, so the plugins are bumped to
# X, and pinned, after it (RELEASING.md). --before-build checks what the build
# needs: the binaries' own places and that tag vX is unused, not the
# che-telegram-mcp plugin nor the pins of the che-slack-mcp and che-line-mcp
# plugins (wrapper and README), which still name the previous version then.
#
# Usage:
#   scripts/release/check-versions.sh [--expect X.Y.Z] [--expect-plugin X.Y.Z]
#                                     [--root DIR] [--no-tag-check] [--no-remote]
#                                     [--require-sha256 | --before-build]
#
#   --expect X.Y.Z   the binary version to require (default: CLIBootstrap.swift)
#   --expect-plugin X.Y.Z  the plugin version to require (default: plugin.json)
#   --root DIR       the repository to check (default: this script's repository)
#   --no-tag-check   check consistency only, not that tag vX.Y.Z is still unused
#   --no-remote      look for the tag locally only, not on origin
#   --require-sha256 .build/dist/vX/<Binary>.sha256 must exist, and the pins
#                    equal it
#   --before-build   only the binaries' places (sources, manifests, binary
#                    CHANGELOGs) and the tag, and that the che-slack-mcp and
#                    che-line-mcp plugin versions agree; not the plugins' pins
#
# Exit: 0 every place agrees; 1 something does not (every problem is listed);
#       2 usage error or the binary version cannot be read.

set -u
export LC_ALL=C

ROOT=""
EXPECT=""
EXPECT_PLUGIN=""
TAG_CHECK=1
REMOTE=1
REQUIRE_SHA256=0
BEFORE_BUILD=0
while [ $# -gt 0 ]; do
    case "$1" in
        # An empty value is refused rather than read as "use the default": a
        # caller passing --expect "$V" with V unset would otherwise check nothing.
        --expect) [ -n "${2:-}" ] || { echo "check-versions: --expect needs a version" >&2; exit 2; }
            EXPECT=$2; shift 2 ;;
        --expect-plugin) [ -n "${2:-}" ] || { echo "check-versions: --expect-plugin needs a version" >&2; exit 2; }
            EXPECT_PLUGIN=$2; shift 2 ;;
        --root) [ -n "${2:-}" ] || { echo "check-versions: --root needs a directory" >&2; exit 2; }
            ROOT=$2; shift 2 ;;
        --no-tag-check) TAG_CHECK=0; shift ;;
        --no-remote) REMOTE=0; shift ;;
        --require-sha256) REQUIRE_SHA256=1; shift ;;
        --before-build) BEFORE_BUILD=1; shift ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "check-versions: unknown option: $1" >&2; exit 2 ;;
    esac
done
if [ "$REQUIRE_SHA256" = 1 ] && [ "$BEFORE_BUILD" = 1 ]; then
    echo "check-versions: --require-sha256 checks the plugins' pins, which --before-build leaves out" >&2
    exit 2
fi
[ -n "$ROOT" ] || ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" 2>/dev/null || { echo "check-versions: cannot enter $ROOT" >&2; exit 2; }

XYZ='^[0-9]+\.[0-9]+\.[0-9]+$'
PROBLEMS=0
ok()  { echo "✓ $1: $2"; }
bad() { echo "✗ $1"; PROBLEMS=$((PROBLEMS + 1)); }

# found <file> <sed -E program>: every distinct value the program prints, space-separated.
found() { [ -f "$1" ] && sed -nE "$2" "$1" | sort -u | tr '\n' ' ' | sed 's/ $//'; }

# expect <file> <what> <wanted> <value>
expect() {
    if [ -z "$4" ]; then bad "$1: $2 not found"
    elif [ "$4" = "$3" ]; then ok "$1" "$2 $3"
    else bad "$1: $2 is $4, expected $3"; fi
}

# json <file> <python expression over d>: prints the value, or nothing.
json() {
    [ -f "$1" ] && python3 -I -c '
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    v = eval(sys.argv[2])  # the expression is built from fixed strings in this script only
except Exception:
    v = None
print(v if isinstance(v, str) else "")' "$1" "$2"
}

# has_section <file> <version>: the CHANGELOG has a line starting "## [version]"
# (a "### [version]" heading or the text inside a sentence does not count).
has_section() { [ -f "$1" ] && awk -v h="## [$2]" 'index($0, h) == 1 { found = 1 } END { exit !found }' "$1"; }

# section_mentions <file> <section version> <version>: that section names the
# version as a whole: not part of 10.8.0, 0.8.01 or 0.8.0.1. A sentence-ending
# "0.8.0." still counts.
section_mentions() {
    awk -v h="## [$2]" -v v="$3" '
        index($0, h) == 1 { inside = 1; next }
        inside && index($0, "## [") == 1 { exit }
        inside { line = $0; while ((i = index(line, v)) > 0) {
            # substr(s, 0, 1) is the first character in macOS awk, so a match at
            # the start of the line needs its own case.
            before = (i > 1) ? substr(line, i - 1, 1) : ""
            after = substr(line, i + length(v), 2)
            if (before !~ /[0-9.]/ && after !~ /^[0-9]/ && after !~ /^\.[0-9]/) { hit = 1; exit }
            line = substr(line, i + 1) } }
        END { exit hit ? 0 : 1 }' "$1"
}

# ------------------------------------------------------------ binary version
ALL_SRC=che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
ALL_SRC_VERSION='s/^[[:space:]]*public static let version = "([^"]*)".*/\1/p'
if [ -z "$EXPECT" ]; then
    EXPECT=$(found "$ALL_SRC" "$ALL_SRC_VERSION")
    [ -n "$EXPECT" ] || { echo "check-versions: cannot read the binary version from $ALL_SRC" >&2; exit 2; }
fi
if ! [[ "$EXPECT" =~ $XYZ ]]; then
    echo "check-versions: binary version \"$EXPECT\" is not x.y.z" >&2
    exit 2
fi
X=$EXPECT

README=plugins/che-telegram-mcp/README.md
PLUGIN_JSON=plugins/che-telegram-mcp/.claude-plugin/plugin.json
PLUGIN_CHANGELOG=plugins/che-telegram-mcp/CHANGELOG.md

echo "Binary version $X"
expect "$ALL_SRC" "CLIBootstrap.version" "$X" "$(found "$ALL_SRC" "$ALL_SRC_VERSION")"
f=che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift
expect "$f" "server version" "$X" "$(found "$f" 's/^[[:space:]]*version: "([^"]*)".*/\1/p')"
for pkg in che-telegram-all-mcp che-telegram-bot-mcp; do
    f=$pkg/mcpb/manifest.json
    expect "$f" "version" "$X" "$(json "$f" 'd["version"]')"
done
for pkg in che-telegram-all-mcp che-telegram-bot-mcp; do
    f=$pkg/CHANGELOG.md
    if has_section "$f" "$X"; then ok "$f" "section ## [$X]"; else bad "$f: no section ## [$X]"; fi
done
# che-slack-mcp ships CheSlackMCP (#114) and slack-all (#112) in the same release.
f=che-slack-mcp/Sources/CheSlackMCPCore/Server.swift
expect "$f" "CheSlackMCPServer.version" "$X" "$(found "$f" 's/^[[:space:]]*public static let version = "([^"]*)".*/\1/p')"
f=che-slack-mcp/Sources/slack-all/main.swift
expect "$f" "slack-all version" "$X" "$(found "$f" 's/^[[:space:]]*version: "([^"]*)".*/\1/p')"
# che-line-mcp ships CheLineMCP (#207); its other tools report no version.
f=che-line-mcp/Sources/CheLineMCPCore/Server.swift
expect "$f" "LineServer.version" "$X" "$(found "$f" 's/^[[:space:]]*public static let version = "([^"]*)".*/\1/p')"
for pkg in che-slack-mcp che-line-mcp; do
    f=$pkg/CHANGELOG.md
    if has_section "$f" "$X"; then ok "$f" "section ## [$X]"; else bad "$f: no section ## [$X]"; fi
done

if [ "$BEFORE_BUILD" = 1 ]; then
    echo ""
    echo "The che-telegram-mcp plugin is not checked (--before-build): it is bumped to $X and pinned after the build."
    for plugin in che-slack-mcp che-line-mcp; do
        echo "The $plugin plugin's pins (its wrapper and README) are not checked, for the same reason."
    done
else
echo ""
echo "Plugin pins of binary $X"
for f in plugins/che-telegram-mcp/bin/che-telegram-{all,bot}-mcp-wrapper.sh plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh \
         plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh; do
    expect "$f" "DESIRED_VERSION" "$X" "$(found "$f" 's/^DESIRED_VERSION="([^"]*)"$/\1/p')"
done
# The sha256 pins (#50, #107). An empty pin is a value here, so the assignments are
# counted instead of read with found.
for pair in che-telegram-mcp/bin/che-telegram-all-mcp:CheTelegramAllMCP \
            che-telegram-mcp/bin/che-telegram-bot-mcp:CheTelegramBotMCP \
            che-slack-mcp/bin/che-slack-mcp:CheSlackMCP \
            che-line-mcp/bin/che-line-mcp:CheLineMCP; do
    f=plugins/${pair%%:*}-wrapper.sh; b=${pair#*:}
    built=".build/dist/v$X/$b.sha256"
    [ -f "$f" ] || { bad "$f: not found"; continue; }
    nv=$(grep -c '^SHA256_PIN_VERSION=' "$f"); np=$(grep -c '^SHA256_PIN=' "$f")
    [ "$nv" = 1 ] || bad "$f: SHA256_PIN_VERSION must be assigned once (found $nv)"
    [ "$np" = 1 ] || bad "$f: SHA256_PIN must be assigned once (found $np)"
    [ "$nv" = 1 ] && [ "$np" = 1 ] || continue
    pv=$(sed -nE 's/^SHA256_PIN_VERSION="([^"]*)"$/\1/p' "$f")
    pin=$(sed -nE 's/^SHA256_PIN="([^"]*)"$/\1/p' "$f")
    if [ -n "$pin" ] && ! [[ "$pin" =~ ^[0-9a-f]{64}$ ]]; then
        bad "$f: SHA256_PIN is not 64 lowercase hex digits"
    elif { [ -n "$pv" ] && [ -z "$pin" ]; } || { [ -z "$pv" ] && [ -n "$pin" ]; }; then
        bad "$f: only one of SHA256_PIN_VERSION and SHA256_PIN is set"
    elif [ -n "$pin" ] && [ "$pv" != "$X" ]; then
        bad "$f: SHA256_PIN is for v$pv, expected $X (it is set with DESIRED_VERSION, from the build; RELEASING.md)"
    elif [ -z "$pin" ]; then
        bad "$f: SHA256_PIN is not set, so the wrapper would download nothing; set it from $built (RELEASING.md)"
    elif [ -f "$built" ]; then
        if [ "$(tr -d '[:space:]' < "$built")" = "$pin" ]; then ok "$f" "SHA256_PIN matches $built"
        else bad "$f: SHA256_PIN does not match $built"; fi
    elif [ "$REQUIRE_SHA256" = 1 ]; then
        bad "$f: $built not found, so SHA256_PIN cannot be checked against the build"
    else
        ok "$f" "SHA256_PIN set for v$X ($built is not here to compare with)"
    fi
done
expect CLAUDE.md "pin note" "$X" "$(found CLAUDE.md 's/.*目前 ([0-9][0-9.]*).*/\1/p')"
for b in CheTelegramAllMCP CheTelegramBotMCP; do
    expect "$README" "download URL ($b)" "$X" "$(found "$README" "s#.*releases/download/v([^/]*)/$b( .*|\$)#\\1#p")"
    expect "$README" "version record line ($b)" "$X" "$(found "$README" "s#^echo ([^ ]*) > ~/bin/\\.$b\\.version\$#\\1#p")"
done
for p in che-telegram-all-mcp che-telegram-bot-mcp; do
    expect "$README" "Version section pin ($p)" "$X" "$(found "$README" "/^Plugin version: /s/.*\`$p\` v([0-9][^ ]*).*/\\1/p")"
done
# No wrapper downloads slack-all: the Slack README gives both addresses (#112).
f=plugins/che-slack-mcp/README.md
for a in slack-all slack-all.sha256; do
    expect "$f" "download URL ($a)" "$X" "$(found "$f" "s#.*releases/download/v([^/]*)/$a( .*|\$)#\\1#p")"
done
for pair in che-slack-mcp:CheSlackMCP che-line-mcp:CheLineMCP; do
    f=plugins/${pair%%:*}/README.md; b=${pair#*:}
    expect "$f" "download URL ($b)" "$X" "$(found "$f" "s#.*releases/download/v([^/]*)/$b( .*|\$)#\\1#p")"
    expect "$f" "version record line ($b)" "$X" "$(found "$f" "s#^echo ([^ ]*) > ~/bin/\\.$b\\.version\$#\\1#p")"
done

# ------------------------------------------------------------ plugin version
P_JSON=$(json "$PLUGIN_JSON" 'd["version"]')
P=${EXPECT_PLUGIN:-$P_JSON}
if [ -n "$EXPECT_PLUGIN" ] && ! [[ "$EXPECT_PLUGIN" =~ $XYZ ]]; then
    echo "check-versions: plugin version \"$EXPECT_PLUGIN\" is not x.y.z" >&2
    exit 2
fi
echo ""
echo "che-telegram-mcp plugin version ${P:-?}"
if [ -z "$P" ]; then
    bad "$PLUGIN_JSON: plugin version not found"
else
    if [ -z "$EXPECT_PLUGIN" ] && ! [[ "$P_JSON" =~ $XYZ ]]; then
        bad "$PLUGIN_JSON: plugin version \"$P_JSON\" is not x.y.z"
    fi
    expect "$PLUGIN_JSON" "plugin version" "$P" "$P_JSON"
    f=.claude-plugin/marketplace.json
    expect "$f" "che-telegram-mcp version" "$P" \
        "$(json "$f" 'next(p["version"] for p in d["plugins"] if p["name"] == "che-telegram-mcp")')"
    expect "$README" "Plugin version" "$P" "$(found "$README" 's/^Plugin version: ([^ ]*) .*/\1/p')"
    if ! has_section "$PLUGIN_CHANGELOG" "$P"; then
        bad "$PLUGIN_CHANGELOG: no section ## [$P]"
    elif section_mentions "$PLUGIN_CHANGELOG" "$P" "$X"; then
        ok "$PLUGIN_CHANGELOG" "section ## [$P] mentions $X"
    else
        bad "$PLUGIN_CHANGELOG: section ## [$P] does not mention $X"
    fi
fi
fi

# ------------------------------------ che-slack-mcp and che-line-mcp plugin versions
# Independent of the che-telegram-mcp plugin version: plugin.json and the
# marketplace entry agree, and the CHANGELOG section of that version names $X.
MARKETPLACE=.claude-plugin/marketplace.json
OWN_VERSIONS=""  # for the last line
check_own_version() { # <plugin>
    local plugin=$1 manifest=plugins/$1/.claude-plugin/plugin.json changelog=plugins/$1/CHANGELOG.md v market
    v=$(json "$manifest" 'd["version"]')
    # $plugin is one of the two fixed names below.
    market=$(json "$MARKETPLACE" "next(p[\"version\"] for p in d[\"plugins\"] if p[\"name\"] == \"$plugin\")")
    OWN_VERSIONS="$OWN_VERSIONS, $plugin plugin $v"
    echo ""
    echo "$plugin plugin version ${v:-?}"
    if [ -z "$v" ]; then
        bad "$manifest: plugin version not found"
    elif ! [[ "$v" =~ $XYZ ]]; then
        bad "$manifest: plugin version \"$v\" is not x.y.z"
    fi
    if [ -z "$market" ]; then bad "$MARKETPLACE: $plugin version not found"; return; fi
    [ -n "$v" ] || return
    if [ "$v" != "$market" ]; then
        bad "$plugin plugin version: $manifest says $v, $MARKETPLACE says $market"
        return
    fi
    ok "$manifest" "$plugin plugin version $v, as in $MARKETPLACE"
    # Before the build the plugin still pins the previous version.
    if [ "$BEFORE_BUILD" = 1 ] || ! [[ "$v" =~ $XYZ ]]; then return; fi
    if ! has_section "$changelog" "$v"; then
        bad "$changelog: no section ## [$v]"
    elif section_mentions "$changelog" "$v" "$X"; then
        ok "$changelog" "section ## [$v] names $X"
    else
        bad "$changelog: section ## [$v] does not mention $X — raise the $plugin plugin version with a new pin, and name $X in its section"
    fi
}
for plugin in che-slack-mcp che-line-mcp; do check_own_version "$plugin"; done

# ---------------------------------------------------------------------- tags
# A version that was released is never released again: wrappers download only
# when the version changes, so a re-signed v$X would never reach anyone.
# git ls-remote's stderr goes to a file made by mktemp, not to a name another
# user of TMPDIR could predict and plant first (#94); it is removed on every
# way out, an interrupt included.
LS_REMOTE_ERR=""
trap '[ -z "$LS_REMOTE_ERR" ] || rm -f "$LS_REMOTE_ERR"' EXIT
trap 'exit 130' INT TERM
if [ "$TAG_CHECK" = 1 ]; then
    echo ""
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        bad "$ROOT is not a git repository, so tag v$X cannot be checked"
    elif git rev-parse -q --verify "refs/tags/v$X" >/dev/null; then
        bad "tag v$X already exists locally — a released version is never published again; bump the version"
    elif [ "$REMOTE" = 0 ]; then
        ok "tags" "v$X does not exist locally (origin not checked)"
    elif ! LS_REMOTE_ERR=$(mktemp "${TMPDIR:-/tmp}/check-versions-ls-remote.XXXXXX"); then
        bad "cannot create a temporary file in ${TMPDIR:-/tmp} for git ls-remote's errors, so origin's tags were not checked"
    # Only stdout lists tags; git writes warnings (a redirected URL, a new SSH
    # host key) to stderr even when the listing succeeds.
    elif ! remote_tags=$(git ls-remote --tags origin "refs/tags/v$X" 2>"$LS_REMOTE_ERR"); then
        bad "cannot list origin's tags ($(head -1 "$LS_REMOTE_ERR")) — rerun when origin is reachable, or pass --no-remote to check local tags only"
    elif [ -n "$remote_tags" ]; then
        bad "tag v$X already exists on origin — a released version is never published again; bump the version"
    else
        ok "tags" "v$X exists neither locally nor on origin"
    fi
fi

echo ""
if [ "$PROBLEMS" -eq 0 ]; then
    if [ "$BEFORE_BUILD" = 1 ]; then echo "The binaries' places agree on $X (the plugins' pins were not checked)."
    else echo "All versions agree: binary $X, che-telegram-mcp plugin $P$OWN_VERSIONS."; fi
    exit 0
fi
echo "$PROBLEMS problem(s) above; fix them before releasing v$X."
exit 1
