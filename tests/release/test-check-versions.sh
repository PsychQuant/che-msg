#!/bin/bash
# scripts/release/check-versions.sh refuses a release whose version is not the
# same everywhere it is pinned (PsychQuant/che-msg#40, #114).
#
# Copies the files that pin a version from HEAD into a scratch git repo, breaks
# one place at a time, and checks that the script names that place and only
# that place. Nothing outside the scratch directory is read or written; the
# "origin" used for the remote tag check is a bare repo inside it.
#
# Tests:
#   1. HEAD as it is: every place agrees, exit 0.
#   2. One case per checked place: a different version there is reported by
#      file and by what was checked, exit 1, and nothing else is reported.
#   3. A file that is missing is reported as "not found".
#   4. A feature's minimum version in the plugin README is not a pin: changing
#      it is not reported.
#   5. --expect with another version reports every place.
#   6. Tag vX already exists locally, or on origin: refused.
#   7. --expect that is not x.y.z, an empty option value, or an unknown
#      option: exit 2.
#   8. Edges found by the #40 verify: a longer version (X.1, 1X) does not count
#      as naming X; X at the start of a line does; "### [X]" is not the section;
#      a second, different pin in one file is reported; the marketplace's
#      plugin order does not matter; a plugin version that is not x.y.z is
#      reported; a warning from git ls-remote on stderr is not a tag.
#   9. git ls-remote's stderr goes to a file made by mktemp (owner-only), not
#      to a predictable name in TMPDIR, and the file is removed whether the
#      listing succeeds or fails; when no such file can be made, the tag check
#      fails instead of being skipped (#94).
#  10. che-slack-mcp (#114): its binary pins are among the places of test 2
#      and reported by --expect; a missing slack-all main.swift is "not
#      found"; the versions in the Slack README's prose are not pins; the
#      che-slack-mcp plugin version is independent of the che-telegram-mcp
#      plugin's: plugin.json and the marketplace entry agree (a mismatch names
#      both), it is x.y.z, and its section in the plugin's CHANGELOG names X,
#      so a new pin without a new plugin version is reported (#164).
#      The README's two slack-all downloads (#112) are pins as well.
#      che-line-mcp (#207) is held to the same, except that it has no
#      second tool with a version.
#  11. The wrappers' sha256 pins (#50): HEAD's pins pass without a build to
#      compare them with; empty pins are reported (a wrapper without one
#      downloads nothing); a pin for vX that matches
#      .build/dist/vX/<Binary>.sha256 passes; one that does not match, one for
#      another version, one that is not 64 lowercase hex digits, a pin without
#      its version or a version without its pin, and a second assignment are
#      each reported, and nothing else is. --require-sha256 also refuses a pin
#      with no .build/dist/vX file to compare, and passes matching pins. The
#      che-slack-mcp and che-line-mcp wrappers are held to the same (#107, #207).
#  12. --before-build checks the binary's places (the che-slack-mcp and
#      che-line-mcp sources and CHANGELOGs among them) and the tag, not the
#      che-telegram-mcp plugin or the pins of the che-slack-mcp and
#      che-line-mcp plugins: those, bumped and pinned after the build, may
#      still name the previous version (and the default mode reports it); a binary place that differs and an existing tag are still
#      refused; --require-sha256 with it is a usage error.
#
# Usage:
#   bash tests/release/test-check-versions.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
# Expected listings are in C collation; the maintainer's shell is usually UTF-8.
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CHECK="${CHECK_VERSIONS_UNDER_TEST:-$ROOT/scripts/release/check-versions.sh}"

FILES=(
    che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
    che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift
    che-telegram-all-mcp/mcpb/manifest.json
    che-telegram-bot-mcp/mcpb/manifest.json
    plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
    plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
    CLAUDE.md
    plugins/che-telegram-mcp/README.md
    che-telegram-all-mcp/CHANGELOG.md
    che-telegram-bot-mcp/CHANGELOG.md
    plugins/che-telegram-mcp/CHANGELOG.md
    plugins/che-telegram-mcp/.claude-plugin/plugin.json
    .claude-plugin/marketplace.json
    che-slack-mcp/Sources/CheSlackMCPCore/Server.swift
    che-slack-mcp/Sources/slack-all/main.swift
    che-slack-mcp/CHANGELOG.md
    plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh
    plugins/che-slack-mcp/README.md
    plugins/che-slack-mcp/.claude-plugin/plugin.json
    plugins/che-slack-mcp/CHANGELOG.md
    che-line-mcp/Sources/CheLineMCPCore/Server.swift
    che-line-mcp/CHANGELOG.md
    plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
    plugins/che-line-mcp/README.md
    plugins/che-line-mcp/.claude-plugin/plugin.json
    plugins/che-line-mcp/CHANGELOG.md
)

FAIL=0
TOTAL=0
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }
test_case() { TOTAL=$((TOTAL + 1)); echo "Test: $1"; }

SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/check-versions-XXXXXX") || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
# The scripts under test create temp files; keep them inside the scratch directory.
export TMPDIR="$SCRATCH/tmp"
mkdir -p "$TMPDIR"
trap 'rm -rf "$SCRATCH"' EXIT

# fresh_copy <name>: a git repo holding the FILES as committed at HEAD; prints its path.
fresh_copy() {
    local dir="$SCRATCH/$1" f
    mkdir -p "$dir"
    for f in "${FILES[@]}"; do
        mkdir -p "$dir/$(dirname "$f")"
        git -C "$ROOT" show "HEAD:$f" > "$dir/$f" || { echo "ERROR: cannot read $f at HEAD" >&2; exit 1; }
    done
    git -C "$dir" init -q && git -C "$dir" add -A && \
        git -C "$dir" -c user.name=t -c user.email=t@example.invalid commit -q -m base || exit 1
    echo "$dir"
}

# edit <dir> <file> <python expression over s>: rewrites the file; the expression
# must change it, so a case can never pass because its edit silently missed.
edit() {
    python3 -I - "$1/$2" "$3" <<'PY' || { echo "ERROR: edit of $2 failed" >&2; exit 1; }
import re, sys, json
path, expr = sys.argv[1:3]
s = open(path, encoding="utf-8").read()
def one(old, new):
    if s.count(old) != 1:
        sys.exit(f"expected exactly one {old!r} in {path}, found {s.count(old)}")
    return s.replace(old, new)
def section(heading, old, new):
    start = s.index(heading)
    end = s.find("\n## [", start + 1)
    end = len(s) if end < 0 else end
    body = s[start:end]
    if old not in body:
        sys.exit(f"{old!r} not in section {heading!r} of {path}")
    return s[:start] + body.replace(old, new) + s[end:]
# expr comes only from the CASES table in this file, never from outside input.
t = eval(expr)
if t == s:
    sys.exit(f"edit left {path} unchanged")
open(path, "w", encoding="utf-8").write(t)
PY
}

# run <dir> [args...]: runs the script; sets OUT and RC.
run() {
    local dir=$1; shift
    OUT=$(bash "$CHECK" --root "$dir" "$@" 2>&1); RC=$?
}
crosses() { printf '%s\n' "$OUT" | grep -c '^✗'; }

BASE=$(fresh_copy base)
X=$(sed -nE 's/^[[:space:]]*public static let version = "([^"]*)".*/\1/p' "$BASE/${FILES[0]}")
P=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$BASE/plugins/che-telegram-mcp/.claude-plugin/plugin.json")
LP=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$BASE/plugins/che-line-mcp/.claude-plugin/plugin.json")
SP=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$BASE/plugins/che-slack-mcp/.claude-plugin/plugin.json")
B="$(( ${X%%.*} + 1 )).0.0"     # a version that differs from X
PB="$(( ${P%%.*} + 1 )).0.0"
SPB="$(( ${SP%%.*} + 1 )).0.0"
LPB="$(( ${LP%%.*} + 1 )).0.0"
echo "HEAD pins binary $X, che-telegram-mcp plugin $P, che-slack-mcp plugin $SP, che-line-mcp plugin $LP"

# ------------------------------------------------------------------- baseline
test_case "HEAD as it is"
run "$BASE" --no-remote
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC:"$'\n'"$OUT"; fi

# ------------------------------------------------------------- one per place
# name | file | python edit | fragment the report must contain
CASES=(
"CLIBootstrap|che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift|one('version = \"$X\"', 'version = \"$B\"')|CLIBootstrap.swift: CLIBootstrap.version is $B"
"bot server|che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift|one('version: \"$X\"', 'version: \"$B\"')|Server.swift: server version is $B"
"all manifest|che-telegram-all-mcp/mcpb/manifest.json|one('\"version\": \"$X\"', '\"version\": \"$B\"')|che-telegram-all-mcp/mcpb/manifest.json: version is $B"
"bot manifest|che-telegram-bot-mcp/mcpb/manifest.json|one('\"version\": \"$X\"', '\"version\": \"$B\"')|che-telegram-bot-mcp/mcpb/manifest.json: version is $B"
"all wrapper|plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh|one('DESIRED_VERSION=\"$X\"', 'DESIRED_VERSION=\"$B\"')|che-telegram-all-mcp-wrapper.sh: DESIRED_VERSION is $B"
"bot wrapper|plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh|one('DESIRED_VERSION=\"$X\"', 'DESIRED_VERSION=\"$B\"')|che-telegram-bot-mcp-wrapper.sh: DESIRED_VERSION is $B"
"CLAUDE.md|CLAUDE.md|one('目前 $X', '目前 $B')|CLAUDE.md: pin note is $B"
"README all URL|plugins/che-telegram-mcp/README.md|one('download/v$X/CheTelegramAllMCP ', 'download/v$B/CheTelegramAllMCP ')|README.md: download URL (CheTelegramAllMCP) is $B"
"README bot URL|plugins/che-telegram-mcp/README.md|one('download/v$X/CheTelegramBotMCP ', 'download/v$B/CheTelegramBotMCP ')|README.md: download URL (CheTelegramBotMCP) is $B"
"README all record|plugins/che-telegram-mcp/README.md|one('echo $X > ~/bin/.CheTelegramAllMCP.version', 'echo $B > ~/bin/.CheTelegramAllMCP.version')|README.md: version record line (CheTelegramAllMCP) is $B"
"README bot record|plugins/che-telegram-mcp/README.md|one('echo $X > ~/bin/.CheTelegramBotMCP.version', 'echo $B > ~/bin/.CheTelegramBotMCP.version')|README.md: version record line (CheTelegramBotMCP) is $B"
"README all pin|plugins/che-telegram-mcp/README.md|one('\`che-telegram-all-mcp\` v$X', '\`che-telegram-all-mcp\` v$B')|README.md: Version section pin (che-telegram-all-mcp) is $B"
"README bot pin|plugins/che-telegram-mcp/README.md|one('\`che-telegram-bot-mcp\` v$X', '\`che-telegram-bot-mcp\` v$B')|README.md: Version section pin (che-telegram-bot-mcp) is $B"
"all CHANGELOG|che-telegram-all-mcp/CHANGELOG.md|one('## [$X]', '## [$B]')|che-telegram-all-mcp/CHANGELOG.md: no section ## [$X]"
"bot CHANGELOG|che-telegram-bot-mcp/CHANGELOG.md|one('## [$X]', '## [$B]')|che-telegram-bot-mcp/CHANGELOG.md: no section ## [$X]"
"plugin CHANGELOG mention|plugins/che-telegram-mcp/CHANGELOG.md|section('## [$P]', '$X', '$B')|plugins/che-telegram-mcp/CHANGELOG.md: section ## [$P] does not mention $X"
"plugin CHANGELOG section|plugins/che-telegram-mcp/CHANGELOG.md|one('## [$P]', '## [$PB]')|plugins/che-telegram-mcp/CHANGELOG.md: no section ## [$P]"
"plugin.json|plugins/che-telegram-mcp/.claude-plugin/plugin.json|one('\"version\": \"$P\"', '\"version\": \"$PB\"')|plugin.json: plugin version is $PB"
"marketplace|.claude-plugin/marketplace.json|json.dumps({**json.loads(s), 'plugins': [dict(p, version='$PB') if p['name'] == 'che-telegram-mcp' else p for p in json.loads(s)['plugins']]}, indent=2) + '\n'|.claude-plugin/marketplace.json: che-telegram-mcp version is $PB"
"README plugin version|plugins/che-telegram-mcp/README.md|one('Plugin version: $P ', 'Plugin version: $PB ')|README.md: Plugin version is $PB"
"Slack server|che-slack-mcp/Sources/CheSlackMCPCore/Server.swift|one('version = \"$X\"', 'version = \"$B\"')|che-slack-mcp/Sources/CheSlackMCPCore/Server.swift: CheSlackMCPServer.version is $B"
"slack-all|che-slack-mcp/Sources/slack-all/main.swift|one('version: \"$X\"', 'version: \"$B\"')|che-slack-mcp/Sources/slack-all/main.swift: slack-all version is $B"
"Slack wrapper|plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh|one('DESIRED_VERSION=\"$X\"', 'DESIRED_VERSION=\"$B\"')|plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh: DESIRED_VERSION is $B"
"Slack README URL|plugins/che-slack-mcp/README.md|one('download/v$X/CheSlackMCP ', 'download/v$B/CheSlackMCP ')|plugins/che-slack-mcp/README.md: download URL (CheSlackMCP) is $B"
"Slack README record|plugins/che-slack-mcp/README.md|one('echo $X > ~/bin/.CheSlackMCP.version', 'echo $B > ~/bin/.CheSlackMCP.version')|plugins/che-slack-mcp/README.md: version record line (CheSlackMCP) is $B"
"slack-all URL|plugins/che-slack-mcp/README.md|one('download/v$X/slack-all ', 'download/v$B/slack-all ')|plugins/che-slack-mcp/README.md: download URL (slack-all) is $B"
"slack-all sha256 URL|plugins/che-slack-mcp/README.md|one('download/v$X/slack-all.sha256 ', 'download/v$B/slack-all.sha256 ')|plugins/che-slack-mcp/README.md: download URL (slack-all.sha256) is $B"
"Slack CHANGELOG|che-slack-mcp/CHANGELOG.md|one('## [$X]', '## [$B]')|che-slack-mcp/CHANGELOG.md: no section ## [$X]"
"Slack plugin.json|plugins/che-slack-mcp/.claude-plugin/plugin.json|one('\"version\": \"$SP\"', '\"version\": \"$SPB\"')|plugins/che-slack-mcp/.claude-plugin/plugin.json says $SPB, .claude-plugin/marketplace.json says $SP"
"Slack marketplace|.claude-plugin/marketplace.json|json.dumps({**json.loads(s), 'plugins': [dict(p, version='$SPB') if p['name'] == 'che-slack-mcp' else p for p in json.loads(s)['plugins']]}, indent=2) + '\n'|plugins/che-slack-mcp/.claude-plugin/plugin.json says $SP, .claude-plugin/marketplace.json says $SPB"
"LINE server|che-line-mcp/Sources/CheLineMCPCore/Server.swift|one('version = \"$X\"', 'version = \"$B\"')|che-line-mcp/Sources/CheLineMCPCore/Server.swift: LineServer.version is $B"
"LINE wrapper|plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh|one('DESIRED_VERSION=\"$X\"', 'DESIRED_VERSION=\"$B\"')|plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh: DESIRED_VERSION is $B"
"LINE README URL|plugins/che-line-mcp/README.md|one('download/v$X/CheLineMCP ', 'download/v$B/CheLineMCP ')|plugins/che-line-mcp/README.md: download URL (CheLineMCP) is $B"
"LINE README record|plugins/che-line-mcp/README.md|one('echo $X > ~/bin/.CheLineMCP.version', 'echo $B > ~/bin/.CheLineMCP.version')|plugins/che-line-mcp/README.md: version record line (CheLineMCP) is $B"
"LINE CHANGELOG|che-line-mcp/CHANGELOG.md|one('## [$X]', '## [$B]')|che-line-mcp/CHANGELOG.md: no section ## [$X]"
"LINE plugin.json|plugins/che-line-mcp/.claude-plugin/plugin.json|one('\"version\": \"$LP\"', '\"version\": \"$LPB\"')|plugins/che-line-mcp/.claude-plugin/plugin.json says $LPB, .claude-plugin/marketplace.json says $LP"
"LINE marketplace|.claude-plugin/marketplace.json|json.dumps({**json.loads(s), 'plugins': [dict(p, version='$LPB') if p['name'] == 'che-line-mcp' else p for p in json.loads(s)['plugins']]}, indent=2) + '\n'|plugins/che-line-mcp/.claude-plugin/plugin.json says $LP, .claude-plugin/marketplace.json says $LPB"
)
i=0
for c in "${CASES[@]}"; do
    i=$((i + 1))
    IFS='|' read -r name file expr want <<< "$c"
    test_case "a different version in: $name"
    D=$(fresh_copy "case-$i"); edit "$D" "$file" "$expr"
    # --expect and --expect-plugin pin both versions, so editing CLIBootstrap.swift
    # or plugin.json (where they are read from by default) is reported there and
    # nowhere else.
    run "$D" --no-remote --expect "$X" --expect-plugin "$P"
    if [ "$RC" -eq 1 ]; then pass "exit 1"; else fail "exit $RC"; fi
    if printf '%s\n' "$OUT" | grep -qF -- "$want"; then pass "reports: $want"; else fail "does not report '$want':"$'\n'"$OUT"; fi
    n=$(crosses)
    if [ "$n" -eq 1 ]; then pass "reports nothing else"; else fail "reports $n problems:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi
done

# -------------------------------------------------------------- missing file
test_case "a missing file"
D=$(fresh_copy missing); rm "$D/che-telegram-bot-mcp/mcpb/manifest.json"
run "$D" --no-remote
if [ "$RC" -eq 1 ]; then pass "exit 1"; else fail "exit $RC"; fi
if printf '%s\n' "$OUT" | grep -qF 'che-telegram-bot-mcp/mcpb/manifest.json: version not found'; then pass "reports the file as not found"; else fail "no not-found report:"$'\n'"$OUT"; fi

test_case "a missing slack-all main.swift (#114)"
D=$(fresh_copy missing-slack-all); rm "$D/che-slack-mcp/Sources/slack-all/main.swift"
run "$D" --no-remote
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF 'che-slack-mcp/Sources/slack-all/main.swift: slack-all version not found'; then pass "reported as not found"; else fail "exit $RC:"$'\n'"$OUT"; fi

# -------------------------------------------------------- not a pin: ignored
test_case "the versions in the Slack README's prose (#114)"
D=$(fresh_copy slack-prose)
edit "$D" plugins/che-slack-mcp/README.md "re.sub(r'(The server binary \`CheSlackMCP\` )[0-9.]+', r'\g<1>0.0.1', s, count=1)"
edit "$D" plugins/che-slack-mcp/README.md "re.sub(r'(Pins \`CheSlackMCP\` )[0-9.]+', r'\g<1>0.0.1', s, count=1)"
run "$D" --no-remote
if [ "$RC" -eq 0 ]; then pass "not reported (exit 0)"; else fail "exit $RC:"$'\n'"$OUT"; fi

test_case "a feature's minimum version in the plugin README"
D=$(fresh_copy minimum)
edit "$D" plugins/che-telegram-mcp/README.md "re.sub(r'Needs \`che-telegram-all-mcp\` [0-9.]+ or later', 'Needs \`che-telegram-all-mcp\` 0.0.1 or later', s, count=1)"
run "$D" --no-remote
if [ "$RC" -eq 0 ]; then pass "not reported (exit 0)"; else fail "exit $RC:"$'\n'"$OUT"; fi

# ------------------------------------------------------------ wrong --expect
test_case "--expect another version"
run "$BASE" --no-remote --expect "$B"
if [ "$RC" -eq 1 ]; then pass "exit 1"; else fail "exit $RC"; fi
n=$(crosses)
# 15 Telegram binary pins, the plugin CHANGELOG's mention of X, 8 Slack pins, 5 LINE pins.
if [ "$n" -ge 29 ]; then pass "reports every binary pin ($n problems)"; else fail "reports only $n problems:"$'\n'"$OUT"; fi
for want in "CheSlackMCPServer.version is $X, expected $B" "slack-all version is $X" "che-slack-mcp-wrapper.sh: DESIRED_VERSION is $X" "download URL (CheSlackMCP) is $X" "version record line (CheSlackMCP) is $X" "che-slack-mcp/CHANGELOG.md: no section ## [$B]" \
            "download URL (slack-all) is $X" "download URL (slack-all.sha256) is $X" \
            "LineServer.version is $X, expected $B" "che-line-mcp-wrapper.sh: DESIRED_VERSION is $X" "download URL (CheLineMCP) is $X" "version record line (CheLineMCP) is $X" "che-line-mcp/CHANGELOG.md: no section ## [$B]"; do
    if printf '%s\n' "$OUT" | grep -qF -- "$want"; then pass "reports: $want"; else fail "does not report '$want'"; fi
done

# ---------------------------------------------------------------------- edges
for longer in "$X.1" "1$X"; do
    test_case "plugin CHANGELOG names only $longer"
    D=$(fresh_copy "longer-${longer//./-}")
    edit "$D" plugins/che-telegram-mcp/CHANGELOG.md "section('## [$P]', '$X', '$longer')"
    run "$D" --no-remote
    if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "section ## [$P] does not mention $X"; then pass "$longer does not count as $X"; else fail "$longer counted as $X (exit $RC)"; fi
done

test_case "plugin CHANGELOG names the version at the start of a line"
D=$(fresh_copy line-start)
edit "$D" plugins/che-telegram-mcp/CHANGELOG.md "section('## [$P]', '$X', '$B')"
edit "$D" plugins/che-telegram-mcp/CHANGELOG.md "re.sub('(?m)^(' + re.escape('## [$P]') + '[^\\n]*\\n)', lambda m: m.group(1) + '\\n$X is the binary version this release pins.\\n', s, count=1)"
run "$D" --no-remote
if [ "$RC" -eq 0 ]; then pass "counted (exit 0)"; else fail "exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi

test_case "a heading that only contains the section's text"
D=$(fresh_copy subheading)
edit "$D" che-telegram-all-mcp/CHANGELOG.md "one('## [$X]', '### [$X]')"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "che-telegram-all-mcp/CHANGELOG.md: no section ## [$X]"; then pass "### [$X] is not the section"; else fail "### [$X] accepted (exit $RC)"; fi

test_case "a second, different pin in one file"
D=$(fresh_copy duplicate)
edit "$D" plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh "s + 'DESIRED_VERSION=\"$B\"\\n'"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "che-telegram-all-mcp-wrapper.sh: DESIRED_VERSION is"; then pass "reported"; else fail "not reported (exit $RC)"; fi

test_case "the marketplace lists another plugin first"
D=$(fresh_copy market-order)
edit "$D" .claude-plugin/marketplace.json "json.dumps({**json.loads(s), 'plugins': sorted(json.loads(s)['plugins'], key=lambda q: q['name'] == 'che-telegram-mcp')}, indent=2) + '\\n'"
run "$D" --no-remote
if [ "$RC" -eq 0 ]; then pass "order does not matter (exit 0)"; else fail "exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi

test_case "a plugin version that is not x.y.z"
D=$(fresh_copy plugin-xyz)
edit "$D" plugins/che-telegram-mcp/.claude-plugin/plugin.json "one('\"version\": \"$P\"', '\"version\": \"${P%.*}\"')"
run "$D" --no-remote
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "plugin version \"${P%.*}\" is not x.y.z"; then pass "reported"; else fail "not reported (exit $RC)"; fi

# The two plugins whose version is their own: name|version|a higher one|binary
OWN_VERSION=("che-slack-mcp|$SP|$SPB|CheSlackMCP" "che-line-mcp|$LP|$LPB|CheLineMCP")
# plugin_version <dir> <plugin> <old> <new>: in its plugin.json and its marketplace entry.
plugin_version() {
    edit "$1" "plugins/$2/.claude-plugin/plugin.json" "one('\"version\": \"$3\"', '\"version\": \"$4\"')"
    edit "$1" .claude-plugin/marketplace.json "json.dumps({**json.loads(s), 'plugins': [dict(p, version='$4') if p['name'] == '$2' else p for p in json.loads(s)['plugins']]}, indent=2) + '\n'"
}
# spectra-scenario: slack-plugin-install / A new pin without a new plugin version / a plugin-only version
for own in "${OWN_VERSION[@]}"; do
    IFS='|' read -r plugin v higher bin <<< "$own"
    test_case "a $plugin plugin version that is not x.y.z (#114, #207)"
    D=$(fresh_copy "$plugin-plugin-xyz"); plugin_version "$D" "$plugin" "$v" "${v%.*}"
    run "$D" --no-remote
    if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "plugins/$plugin/.claude-plugin/plugin.json: plugin version \"${v%.*}\" is not x.y.z"; then pass "reported"; else fail "not reported (exit $RC):"$'\n'"$OUT"; fi

    test_case "the $plugin plugin version moves on its own (#114, #207)"
    D=$(fresh_copy "$plugin-plugin-bump"); plugin_version "$D" "$plugin" "$v" "$higher"
    run "$D" --no-remote --expect "$X" --expect-plugin "$P"
    if [ "$RC" -eq 1 ] && [ "$(crosses)" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "plugins/$plugin/CHANGELOG.md: no section ## [$higher]"; then pass "without a CHANGELOG section: reported, and nothing else"; else fail "exit $RC:"$'\n'"$OUT"; fi
    SECTION="lambda m: '## [$higher] - 2026-12-23\\n\\nPins \`$bin\` $X.\\n\\n' + m.group(0)"
    edit "$D" "plugins/$plugin/CHANGELOG.md" "re.sub('(?m)^' + re.escape('## [$v]'), $SECTION, s, count=1)"
    run "$D" --no-remote
    if [ "$RC" -eq 0 ] && printf '%s\n' "$OUT" | grep -qF "$plugin plugin $higher"; then pass "plugin.json and the marketplace agree, and the section names $X: exit 0"; else fail "exit $RC:"$'\n'"$OUT"; fi
done

test_case "git ls-remote prints a warning on stderr"
D=$(fresh_copy ls-remote-warning)
git clone -q --bare "$D" "$SCRATCH/warn-origin.git" && git -C "$D" remote add origin "$SCRATCH/warn-origin.git" || exit 1
REAL_GIT=$(command -v git)
mkdir -p "$SCRATCH/fakegit"
# shellcheck disable=SC2016  # $1 and $@ belong to the fake git script
printf '#!/bin/bash\n[ "$1" = ls-remote ] && echo "warning: redirecting to https://example.invalid/" >&2\nexec "%s" "$@"\n' "$REAL_GIT" > "$SCRATCH/fakegit/git"
chmod +x "$SCRATCH/fakegit/git"
OUT=$(PATH="$SCRATCH/fakegit:$PATH" bash "$CHECK" --root "$D" 2>&1); RC=$?
if [ "$RC" -eq 0 ]; then pass "the warning is not a tag (exit 0)"; else fail "exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi

test_case "git ls-remote's stderr goes to a private temp file (#94)"
# A fake git records the permissions of the file its stderr is written to: a
# file made by mktemp is the owner's only, one made by a plain redirection
# follows the umask (022 here), as a predictable name in TMPDIR would.
mkdir -p "$SCRATCH/modegit"
# shellcheck disable=SC2016  # $1 and $@ belong to the fake git script
printf '#!/bin/bash\n[ "$1" = ls-remote ] && python3 -I -c "import os; print(oct(os.fstat(2).st_mode & 0o777))" > "%s"\nexec "%s" "$@"\n' \
    "$SCRATCH/stderr-mode" "$REAL_GIT" > "$SCRATCH/modegit/git"
chmod +x "$SCRATCH/modegit/git"
before=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
OUT=$(umask 022; PATH="$SCRATCH/modegit:$PATH" bash "$CHECK" --root "$D" 2>&1); RC=$?
mode=$(cat "$SCRATCH/stderr-mode" 2>/dev/null)
if [ "$RC" -eq 0 ] && [ "$mode" = 0o600 ]; then pass "only its owner can read it (mode $mode)"; else fail "exit $RC, mode ${mode:-not recorded}"; fi
after=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
if [ "$after" = "$before" ]; then pass "removed after the listing"; else fail "TMPDIR entries $before -> $after"; fi
D=$(fresh_copy ls-remote-fails); git -C "$D" remote add origin "$SCRATCH/no-such-origin.git"
OUT=$(PATH="$SCRATCH/modegit:$PATH" bash "$CHECK" --root "$D" 2>&1); RC=$?
after=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
if [ "$RC" -eq 1 ] && [ "$after" = "$before" ]; then pass "removed when origin cannot be listed"; else fail "exit $RC, TMPDIR entries $before -> $after"; fi

test_case "no temporary file can be made for git ls-remote's errors (#94 verify)"
D=$(fresh_copy no-tmpdir)
git clone -q --bare "$D" "$SCRATCH/no-tmpdir-origin.git" && git -C "$D" remote add origin "$SCRATCH/no-tmpdir-origin.git" || exit 1
OUT=$(TMPDIR="$SCRATCH/no-such-dir" bash "$CHECK" --root "$D" 2>&1); RC=$?
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -q "cannot create a temporary file"; then pass "the tag check fails instead of being skipped"; else fail "exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | tail -2)"; fi

# ----------------------------------------------------------- sha256 pins (#50)
ALLW=plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
BOTW=plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
SLACKW=plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh
LINEW=plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
HEX_A=$(printf '%064d' 0 | tr 0 a)
HEX_B=$(printf '%064d' 0 | tr 0 b)
HEX_C=$(printf '%064d' 0 | tr 0 c)
HEX_D=$(printf '%064d' 0 | tr 0 d)
# set_pin <dir> <wrapper> <pin version> <pin>: sets both lines, whatever HEAD
# has in them (either may be empty).
set_pin() {
    python3 -I - "$1/$2" "$3" "$4" <<'PY' || { echo "ERROR: set_pin of $2 failed" >&2; exit 1; }
import re, sys
path, version, pin = sys.argv[1:4]
s = open(path, encoding="utf-8").read()
for var, value in (("SHA256_PIN_VERSION", version), ("SHA256_PIN", pin)):
    s, n = re.subn(r'(?m)^' + var + r'="[^"]*"$', var + '="' + value + '"', s)
    if n != 1:
        sys.exit(f"expected one {var} line in {path}, found {n}")
open(path, "w", encoding="utf-8").write(s)
PY
}
# dist <dir> <binary> <sha256>: the release build's .sha256 for that binary.
dist() { mkdir -p "$1/.build/dist/v$X"; printf '%s\n' "$3" > "$1/.build/dist/v$X/$2.sha256"; }
# expect_one <want>: exit 1, the report names <want>, and nothing else.
expect_one() {
    if [ "$RC" -eq 1 ]; then pass "exit 1"; else fail "exit $RC"; fi
    if printf '%s\n' "$OUT" | grep -qF -- "$1"; then pass "reports: $1"; else fail "does not report '$1':"$'\n'"$OUT"; fi
    n=$(crosses)
    if [ "$n" -eq 1 ]; then pass "reports nothing else"; else fail "reports $n problems:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi
}

test_case "HEAD's sha256 pins, with no build to compare them with"
run "$BASE" --no-remote
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC:"$'\n'"$OUT"; fi
if printf '%s\n' "$OUT" | grep -q "che-telegram-bot-mcp-wrapper.sh: SHA256_PIN set for v$X"; then pass "says the pin is set for v$X"; else fail "no pin line:"$'\n'"$(printf '%s\n' "$OUT" | grep SHA256)"; fi

test_case "sha256 pins not set"
D=$(fresh_copy pin-empty); set_pin "$D" "$ALLW" "" ""; set_pin "$D" "$BOTW" "" ""
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
if [ "$RC" -eq 1 ] && [ "$(crosses)" -eq 2 ]; then pass "exit 1, both wrappers reported"; else fail "exit $RC:"$'\n'"$OUT"; fi
if printf '%s\n' "$OUT" | grep -q 'che-telegram-all-mcp-wrapper.sh: SHA256_PIN is not set'; then pass "says the pin is not set"; else fail "no not-set line:"$'\n'"$OUT"; fi

test_case "sha256 pins for v$X matching .build/dist/v$X"
D=$(fresh_copy pin-match); set_pin "$D" "$ALLW" "$X" "$HEX_A"; set_pin "$D" "$BOTW" "$X" "$HEX_B"
dist "$D" CheTelegramAllMCP "$HEX_A"; dist "$D" CheTelegramBotMCP "$HEX_B"
set_pin "$D" "$SLACKW" "$X" "$HEX_C"; dist "$D" CheSlackMCP "$HEX_C"
set_pin "$D" "$LINEW" "$X" "$HEX_D"; dist "$D" CheLineMCP "$HEX_D"
run "$D" --no-remote
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC:"$'\n'"$OUT"; fi
if printf '%s\n' "$OUT" | grep -qF "SHA256_PIN matches .build/dist/v$X/CheTelegramBotMCP.sha256"; then pass "says the pin matches the build"; else fail "no match line:"$'\n'"$OUT"; fi
for b in CheSlackMCP CheLineMCP; do
    if printf '%s\n' "$OUT" | grep -qF "SHA256_PIN matches .build/dist/v$X/$b.sha256"; then pass "says it of the $b wrapper too (#107, #207)"; else fail "no match line for $b:"$'\n'"$OUT"; fi
done
run "$D" --no-remote --require-sha256
if [ "$RC" -eq 0 ]; then pass "--require-sha256: exit 0"; else fail "--require-sha256: exit $RC:"$'\n'"$OUT"; fi

test_case "a sha256 pin that does not match .build/dist/v$X"
D=$(fresh_copy pin-mismatch); set_pin "$D" "$ALLW" "$X" "$HEX_A"; dist "$D" CheTelegramAllMCP "$HEX_B"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
expect_one "che-telegram-all-mcp-wrapper.sh: SHA256_PIN does not match .build/dist/v$X/CheTelegramAllMCP.sha256"

test_case "a sha256 pin for another version"
D=$(fresh_copy pin-other); set_pin "$D" "$BOTW" "$B" "$HEX_A"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
expect_one "che-telegram-bot-mcp-wrapper.sh: SHA256_PIN is for v$B, expected $X"

test_case "a sha256 pin that is not 64 lowercase hex digits"
D=$(fresh_copy pin-short); set_pin "$D" "$ALLW" "$X" "${HEX_A:1}"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
expect_one "che-telegram-all-mcp-wrapper.sh: SHA256_PIN is not 64 lowercase hex digits"

test_case "a sha256 pin without its version, and a version without its pin"
D=$(fresh_copy pin-half); set_pin "$D" "$BOTW" "" "$HEX_A"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
expect_one "che-telegram-bot-mcp-wrapper.sh: only one of SHA256_PIN_VERSION and SHA256_PIN is set"
D=$(fresh_copy pin-half-version); set_pin "$D" "$ALLW" "$X" ""
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
expect_one "che-telegram-all-mcp-wrapper.sh: only one of SHA256_PIN_VERSION and SHA256_PIN is set"

test_case "a second assignment of SHA256_PIN"
D=$(fresh_copy pin-twice); edit "$D" "$ALLW" "s + 'SHA256_PIN=\"$HEX_A\"\\n'"
run "$D" --no-remote --expect "$X" --expect-plugin "$P"
expect_one "che-telegram-all-mcp-wrapper.sh: SHA256_PIN must be assigned once"

test_case "--require-sha256"
D=$(fresh_copy pin-require-empty); for w in "$ALLW" "$BOTW" "$SLACKW" "$LINEW"; do set_pin "$D" "$w" "" ""; done
run "$D" --no-remote --require-sha256
if [ "$RC" -eq 1 ] && [ "$(crosses)" -eq 4 ]; then pass "empty pins: exit 1, every wrapper reported"; else fail "empty pins: exit $RC:"$'\n'"$OUT"; fi
if printf '%s\n' "$OUT" | grep -qF "che-telegram-bot-mcp-wrapper.sh: SHA256_PIN is not set"; then pass "says the pin is not set"; else fail "no not-set report:"$'\n'"$OUT"; fi
D=$(fresh_copy pin-nodist); set_pin "$D" "$ALLW" "$X" "$HEX_A"; set_pin "$D" "$BOTW" "$X" "$HEX_B"
run "$D" --no-remote --require-sha256
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF ".build/dist/v$X/CheTelegramAllMCP.sha256 not found"; then pass "no build to compare with: refused"; else fail "no build: exit $RC:"$'\n'"$OUT"; fi

# spectra-scenario: slack-plugin-install / The Slack wrapper has no pin / the Slack pin is empty
# spectra-scenario: line-plugin-install / The LINE wrapper has no pin / the LINE pin is empty
for pair in "$SLACKW|CheSlackMCP" "$LINEW|CheLineMCP"; do
    w=${pair%|*}; bin=${pair#*|}; name=${w##*/}
    test_case "the $bin wrapper's sha256 pin not set (#107, #207)"
    D=$(fresh_copy "$bin-pin-empty"); set_pin "$D" "$w" "" ""
    run "$D" --no-tag-check --expect "$X" --expect-plugin "$P"
    expect_one "$name: SHA256_PIN is not set"

    test_case "the $bin wrapper's sha256 pin wrong (#107, #207)"
    D=$(fresh_copy "$bin-pin-mismatch"); set_pin "$D" "$w" "$X" "$HEX_A"; dist "$D" "$bin" "$HEX_B"
    run "$D" --no-remote --expect "$X" --expect-plugin "$P"
    expect_one "$name: SHA256_PIN does not match .build/dist/v$X/$bin.sha256"
    D=$(fresh_copy "$bin-pin-other"); set_pin "$D" "$w" "$B" "$HEX_A"
    run "$D" --no-remote --expect "$X" --expect-plugin "$P"
    expect_one "$name: SHA256_PIN is for v$B, expected $X"
    # Every other wrapper has its build's file.
    D=$(fresh_copy "$bin-pin-nodist")
    for other in "$ALLW|CheTelegramAllMCP" "$BOTW|CheTelegramBotMCP" "$SLACKW|CheSlackMCP" "$LINEW|CheLineMCP"; do
        [ "$other" = "$pair" ] && continue
        dist "$D" "${other#*|}" "$HEX_A"; set_pin "$D" "${other%|*}" "$X" "$HEX_A"
    done
    run "$D" --no-remote --expect "$X" --expect-plugin "$P" --require-sha256
    expect_one ".build/dist/v$X/$bin.sha256 not found"
done

# Installed users get a new pin only with a new plugin version. Everything is
# bumped to $B here except that version, as step 8 of RELEASING.md warns.
# spectra-scenario: slack-plugin-install / A new pin without a new plugin version / the pin moved and the plugin version did not
# spectra-scenario: line-plugin-install / A new pin without a new plugin version / the pin moved and the plugin version did not
for own in "${OWN_VERSION[@]}"; do
    IFS='|' read -r plugin v higher bin <<< "$own"
    test_case "a new $bin pin without a new $plugin plugin version (#164, #207)"
    D=$(fresh_copy "$plugin-plugin-not-bumped")
    # Every other place that names $X as a pin; this plugin's CHANGELOG stays.
    for f in "${FILES[@]}"; do
        [ "$f" = "plugins/$plugin/CHANGELOG.md" ] && continue
        grep -qF -- "$X" "$D/$f" && edit "$D" "$f" "s.replace('$X', '$B')"
    done
    for w in "$ALLW" "$BOTW" "$SLACKW" "$LINEW"; do set_pin "$D" "$w" "$B" "$HEX_A"; done
    mkdir -p "$D/.build/dist/v$B"
    for b in CheTelegramAllMCP CheTelegramBotMCP CheSlackMCP CheLineMCP; do printf '%s\n' "$HEX_A" > "$D/.build/dist/v$B/$b.sha256"; done
    run "$D" --no-remote --require-sha256
    expect_one "plugins/$plugin/CHANGELOG.md: section ## [$v] does not mention $B"
    if printf '%s\n' "$OUT" | grep '^✗' | grep -qF "raise the $plugin plugin version"; then pass "says what to do"; else fail "no advice:"$'\n'"$OUT"; fi
    edit "$D" "plugins/$plugin/CHANGELOG.md" "s.replace('## [Unreleased]', '## [Unreleased]\\n\\nThe wrapper pins $B.', 1)"
    run "$D" --no-remote --require-sha256
    expect_one "plugins/$plugin/CHANGELOG.md: section ## [$v] does not mention $B"
done

# ------------------------------------------------------ before the build (#50)
test_case "--before-build: HEAD"
run "$BASE" --no-remote --before-build
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC:"$'\n'"$OUT"; fi
if printf '%s\n' "$OUT" | grep -q 'plugin.*not checked'; then pass "says the plugin is not checked"; else fail "no plugin-not-checked line:"$'\n'"$OUT"; fi

test_case "--before-build: the plugin still pins the previous version"
D=$(fresh_copy before-build-plugin)
edit "$D" "$ALLW" "one('DESIRED_VERSION=\"$X\"', 'DESIRED_VERSION=\"$B\"')"
set_pin "$D" "$BOTW" "" ""
edit "$D" CLAUDE.md "one('目前 $X', '目前 $B')"
edit "$D" plugins/che-telegram-mcp/README.md "one('download/v$X/CheTelegramAllMCP ', 'download/v$B/CheTelegramAllMCP ')"
edit "$D" plugins/che-telegram-mcp/.claude-plugin/plugin.json "one('\"version\": \"$P\"', '\"version\": \"$PB\"')"
run "$D" --no-remote --before-build --expect "$X"
if [ "$RC" -eq 0 ]; then pass "not reported (exit 0)"; else fail "exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi
run "$D" --no-remote --expect "$X"
if [ "$RC" -eq 1 ] && [ "$(crosses)" -ge 5 ]; then pass "the default mode reports the plugin ($(crosses) problems)"; else fail "default mode: exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi

# spectra-scenario: slack-plugin-install / Before the build / the plugin still pins the previous version
# spectra-scenario: line-plugin-install / Before the build / the plugin still pins the previous version
test_case "--before-build: the binaries are bumped, the plugins still pin the previous version (#107)"
D=$(fresh_copy before-build-bumped)
edit "$D" che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift "one('version = \"$X\"', 'version = \"$B\"')"
edit "$D" che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift "one('version: \"$X\"', 'version: \"$B\"')"
edit "$D" che-slack-mcp/Sources/CheSlackMCPCore/Server.swift "one('version = \"$X\"', 'version = \"$B\"')"
edit "$D" che-slack-mcp/Sources/slack-all/main.swift "one('version: \"$X\"', 'version: \"$B\"')"
edit "$D" che-line-mcp/Sources/CheLineMCPCore/Server.swift "one('version = \"$X\"', 'version = \"$B\"')"
for f in che-telegram-all-mcp/mcpb/manifest.json che-telegram-bot-mcp/mcpb/manifest.json; do
    edit "$D" "$f" "one('\"version\": \"$X\"', '\"version\": \"$B\"')"
done
for f in che-telegram-all-mcp/CHANGELOG.md che-telegram-bot-mcp/CHANGELOG.md che-slack-mcp/CHANGELOG.md che-line-mcp/CHANGELOG.md; do
    edit "$D" "$f" "one('## [$X]', '## [$B]')"
done
run "$D" --no-remote --before-build
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC:"$'\n'"$(printf '%s\n' "$OUT" | grep '^✗')"; fi
for plugin in che-slack-mcp che-line-mcp; do
    if printf '%s\n' "$OUT" | grep -q "$plugin.*not checked"; then pass "says the $plugin plugin's pins are not checked"; else fail "no such line for $plugin:"$'\n'"$OUT"; fi
done
run "$D" --no-remote
for want in "che-slack-mcp-wrapper.sh: DESIRED_VERSION is $X, expected $B" "che-slack-mcp-wrapper.sh: SHA256_PIN is for v$X, expected $B" "download URL (CheSlackMCP) is $X" "download URL (slack-all) is $X" "download URL (slack-all.sha256) is $X" \
            "che-line-mcp-wrapper.sh: DESIRED_VERSION is $X, expected $B" "che-line-mcp-wrapper.sh: SHA256_PIN is for v$X, expected $B" "download URL (CheLineMCP) is $X"; do
    if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF -- "$want"; then pass "the default mode reports: $want"; else fail "the default mode does not report '$want' (exit $RC)"; fi
done

test_case "--before-build: a binary place that differs"
D=$(fresh_copy before-build-binary)
edit "$D" che-telegram-bot-mcp/mcpb/manifest.json "one('\"version\": \"$X\"', '\"version\": \"$B\"')"
run "$D" --no-remote --before-build --expect "$X"
expect_one "che-telegram-bot-mcp/mcpb/manifest.json: version is $B"
D=$(fresh_copy before-build-slack)
edit "$D" che-slack-mcp/Sources/CheSlackMCPCore/Server.swift "one('version = \"$X\"', 'version = \"$B\"')"
run "$D" --no-remote --before-build --expect "$X"
expect_one "CheSlackMCPServer.version is $B"
D=$(fresh_copy before-build-line)
edit "$D" che-line-mcp/Sources/CheLineMCPCore/Server.swift "one('version = \"$X\"', 'version = \"$B\"')"
run "$D" --no-remote --before-build --expect "$X"
expect_one "LineServer.version is $B"

test_case "--before-build: tag v$X exists"
D=$(fresh_copy before-build-tag); git -C "$D" tag "v$X"
run "$D" --no-remote --before-build
if [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qF "tag v$X already exists locally"; then pass "refuses the existing tag"; else fail "exit $RC:"$'\n'"$OUT"; fi

test_case "--before-build with --require-sha256"
run "$BASE" --no-remote --before-build --require-sha256
if [ "$RC" -eq 2 ]; then pass "usage error (exit 2)"; else fail "exit $RC"; fi

# ---------------------------------------------------------------------- tags
test_case "tag v$X exists locally"
D=$(fresh_copy tag-local); git -C "$D" tag "v$X"
run "$D" --no-remote
if [ "$RC" -eq 1 ]; then pass "exit 1"; else fail "exit $RC"; fi
if printf '%s\n' "$OUT" | grep -qF "tag v$X already exists locally"; then pass "refuses the existing tag"; else fail "no tag refusal:"$'\n'"$OUT"; fi
run "$D" --no-remote --no-tag-check
if [ "$RC" -eq 0 ]; then pass "--no-tag-check skips it (exit 0)"; else fail "--no-tag-check: exit $RC"; fi

test_case "tag v$X exists on origin only"
D=$(fresh_copy tag-remote)
git clone -q --bare "$D" "$SCRATCH/origin.git" && git -C "$D" remote add origin "$SCRATCH/origin.git" || exit 1
run "$D"
if [ "$RC" -eq 0 ]; then pass "no tag anywhere: exit 0"; else fail "no tag anywhere: exit $RC:"$'\n'"$OUT"; fi
git -C "$SCRATCH/origin.git" tag "v$X" HEAD
run "$D"
if [ "$RC" -eq 1 ]; then pass "exit 1"; else fail "exit $RC"; fi
if printf '%s\n' "$OUT" | grep -qF "tag v$X already exists on origin"; then pass "refuses the tag on origin"; else fail "no origin refusal:"$'\n'"$OUT"; fi

test_case "origin cannot be listed"
D=$(fresh_copy tag-unreachable); git -C "$D" remote add origin "$SCRATCH/no-such-origin.git"
run "$D"
if [ "$RC" -eq 1 ]; then pass "fails closed (exit 1)"; else fail "exit $RC"; fi
if printf '%s\n' "$OUT" | grep -qF -- "--no-remote"; then pass "says how to check local tags only"; else fail "no hint:"$'\n'"$OUT"; fi

# --------------------------------------------------------------------- usage
test_case "usage errors"
run "$BASE" --expect latest
if [ "$RC" -eq 2 ]; then pass "--expect latest: exit 2"; else fail "--expect latest: exit $RC"; fi
run "$BASE" --bogus
if [ "$RC" -eq 2 ]; then pass "unknown option: exit 2"; else fail "unknown option: exit $RC"; fi
run "$BASE" --expect-plugin 1.x
if [ "$RC" -eq 2 ]; then pass "--expect-plugin 1.x: exit 2"; else fail "--expect-plugin 1.x: exit $RC"; fi
for opt in --expect --expect-plugin --root; do
    run "$BASE" "$opt" ""
    if [ "$RC" -eq 2 ]; then pass "$opt \"\": exit 2"; else fail "$opt \"\": exit $RC"; fi
done

echo ""
echo "Ran $TOTAL test cases, $FAIL failure(s)."
[ "$FAIL" -eq 0 ]
