#!/bin/bash
# Mutation test for tests/che-line-mcp/test-plugin-layout.sh.
#
# A layout test that never fails is worse than none. Each case copies the
# plugin and the files the layout test reads into a scratch tree, breaks ONE
# thing, and asserts the layout test fails with the RIGHT check. The real
# repository is never modified.
#
# Usage:
#   bash tests/che-line-mcp/test-plugin-layout-mutations.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/../.." && pwd)"
LAYOUT_TEST="$SCRIPT_DIR/test-plugin-layout.sh"
if [ ! -d "$REPO/plugins/che-line-mcp" ]; then
    echo "✗ plugins/che-line-mcp not found — nothing to mutate"
    exit 1
fi
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/line-layout-mutations-XXXXXX") || { echo "✗ mktemp failed" >&2; exit 1; }
trap 'rm -rf "${SCRATCH:?}"' EXIT

PASSED=0
FAILED=0
W="bin/che-line-mcp-wrapper.sh"
SHA=$(printf '%064d' 7)

fresh() {   # build a clean scratch tree; echo its plugin dir
    local t="$SCRATCH/tree"
    rm -rf "$t"
    mkdir -p "$t/tests/che-line-mcp" "$t/plugins/che-telegram-mcp" "$t/.claude-plugin" \
             "$t/che-line-mcp/Sources/CheLineMCPCore" "$t/che-line-mcp/Sources/LineLocalReader"
    cp -R "$REPO/plugins/che-line-mcp" "$t/plugins/che-line-mcp"
    rm -rf "$t/plugins/che-line-mcp/server"
    cp -R "$REPO/plugins/che-telegram-mcp/lib" "$t/plugins/che-telegram-mcp/lib"
    cp "$LAYOUT_TEST" "$t/tests/che-line-mcp/"
    cp -R "$REPO/tests/lib" "$t/tests/lib"
    cp "$REPO/.claude-plugin/marketplace.json" "$t/.claude-plugin/"
    cp "$REPO/README.md" "$t/"
    cp "$REPO/che-line-mcp/README.md" "$t/che-line-mcp/"
    cp "$REPO/che-line-mcp/Sources/CheLineMCPCore/Server.swift" "$REPO/che-line-mcp/Sources/CheLineMCPCore/Catalog.swift" \
       "$t/che-line-mcp/Sources/CheLineMCPCore/"
    cp "$REPO/che-line-mcp/Sources/LineLocalReader/Query.swift" "$t/che-line-mcp/Sources/LineLocalReader/"
    echo "$t/plugins/che-line-mcp"
}

run_layout() { bash "$SCRATCH/tree/tests/che-line-mcp/test-plugin-layout.sh" 2>&1; }

# expect_fail <name> <pattern>: the layout test exits non-zero AND prints the
# pattern, so the right check caught it.
expect_fail() {
    local out rc
    out=$(run_layout); rc=$?
    if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -qE "$2"; then
        echo "  ✓ $1"; PASSED=$((PASSED + 1))
    else
        echo "  ✗ $1 (exit $rc; expected /$2/)"
        printf '%s\n' "$out" | sed 's/^/      /'
        FAILED=$((FAILED + 1))
    fi
}
expect_pass() {
    local out rc
    out=$(run_layout); rc=$?
    if [ "$rc" -eq 0 ]; then
        echo "  ✓ $1"; PASSED=$((PASSED + 1))
    else
        echo "  ✗ $1 (exit $rc, expected pass)"
        printf '%s\n' "$out" | sed 's/^/      /'
        FAILED=$((FAILED + 1))
    fi
}
# applied <file> <fixed string>: a mutation that did not take effect tests
# nothing, so it counts as a failure.
applied() { grep -qF -- "$2" "$1" || { echo "  ✗ mutation did not apply in $1: $2"; FAILED=$((FAILED + 1)); }; }
# pin <plugin dir> <pin version> <pin>
pin() { perl -pi -e "s/^SHA256_PIN_VERSION=.*/SHA256_PIN_VERSION=\"$2\"/; s/^SHA256_PIN=.*/SHA256_PIN=\"$3\"/" "$1/$W"; }

DESIRED=$(sed -n 's/^DESIRED_VERSION="\([0-9.]*\)"$/\1/p' "$REPO/plugins/che-line-mcp/$W")

echo "test-plugin-layout-mutations.sh (che-line-mcp)"

P=$(fresh); expect_pass "unmodified copy passes"
P=$(fresh); echo '{ not json' > "$P/.mcp.json"
expect_fail "broken .mcp.json fails closed" "parser crashed"
P=$(fresh); rm "$P/README.md"
expect_fail "missing README fails closed" "parser crashed"
P=$(fresh); mkdir "$P/server"; printf 'someone@example.com\n' > "$P/server/CheLineMCP"
expect_pass "a binary in server/ is not read"

# (a)
P=$(fresh); printf '#!/bin/bash\n' > "$P/bin/test-x.sh"; chmod +x "$P/bin/test-x.sh"
expect_fail "test script in bin/" "FAIL \(a\)"

# (a2)
# spectra-scenario: line-plugin-install / One copy is changed / one line added to the LINE copy
P=$(fresh); echo '# a change made in one copy only' >> "$P/lib/download.sh"
expect_fail "one line added to this plugin's lib/download.sh" "lib/download.sh differs from"
P=$(fresh); echo '# a change made in one copy only' >> "$SCRATCH/tree/plugins/che-telegram-mcp/lib/startup-error.sh"
expect_fail "one line added to che-telegram-mcp's lib/startup-error.sh" "lib/startup-error.sh differs from"
P=$(fresh); rm "$P/lib/download.sh"; ln -s ../../che-telegram-mcp/lib/download.sh "$P/lib/download.sh"
expect_fail "lib/download.sh a link into the other plugin" "lib/download.sh is not a regular file"
P=$(fresh); echo 'echo hello' > "$P/lib/extra.sh"
expect_fail "a file in lib/ that che-telegram-mcp does not have" "lib/extra.sh"
P=$(fresh); perl -pi -e 's/^DOWNLOAD_PLUGIN="che-line-mcp"/DOWNLOAD_PLUGIN="che-slack-mcp"/' "$P/$W"
applied "$P/$W" 'DOWNLOAD_PLUGIN="che-slack-mcp"'
expect_fail "the library told another plugin's name" "FAIL \(a2\)"

# (b) (b2)
P=$(fresh); perl -pi -e 's/"line":/"line-mcp":/' "$P/.mcp.json"; applied "$P/.mcp.json" '"line-mcp":'
expect_fail "server renamed" "FAIL \(b\)"
P=$(fresh); python3 - "$P/.mcp.json" <<'EOF'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d.get("mcpServers", d)["line"]["args"] = ["--exports"]
json.dump(d, open(p, "w"))
EOF
applied "$P/.mcp.json" '"--exports"'
expect_fail "arguments the wrapper would refuse" "the wrapper takes no arguments"
P=$(fresh); perl -pi -e 's/^DESIRED_VERSION=.*/DESIRED_VERSION="0.8.0"/' "$P/$W"
applied "$P/$W" 'DESIRED_VERSION="0.8.0"'
expect_fail "pin differs from the server's version" "FAIL \(b2\)"
P=$(fresh); perl -pi -e 's/^(DESIRED_VERSION="[0-9.]+")$/$1\n[ -n "\${PIN:-}" ] && DESIRED_VERSION="\$PIN"/' "$P/$W"
applied "$P/$W" 'DESIRED_VERSION="$PIN"'
expect_fail "conditional override after the literal pin" "FAIL \(b2\)"

# (b3)
P=$(fresh); pin "$P" "" ""; applied "$P/$W" 'SHA256_PIN=""'
expect_pass "no sha256 pin yet"
P=$(fresh); pin "$P" "$DESIRED" "$SHA"; applied "$P/$W" "SHA256_PIN=\"$SHA\""
expect_pass "a sha256 pin for the pinned version"
P=$(fresh); pin "$P" "0.8.0" "$SHA"
expect_fail "a sha256 pin left from another version" "pins a sha256 for v0.8.0"
P=$(fresh); pin "$P" "$DESIRED" ""
expect_fail "a pinned version without a sha256" "sets only one of"
P=$(fresh); pin "$P" "$DESIRED" "${SHA:1}"
expect_fail "a sha256 pin of 63 digits" "FAIL \(b3\)"
P=$(fresh); perl -pi -e 's/^(SHA256_PIN=".*")$/$1\n[ -n "\${PIN:-}" ] && SHA256_PIN="\$PIN"/' "$P/$W"
applied "$P/$W" 'SHA256_PIN="$PIN"'
expect_fail "a conditional override of the sha256 pin" "FAIL \(b3\)"

# (c)
for key in version description; do
    P=$(fresh); python3 - "$SCRATCH/tree/.claude-plugin/marketplace.json" "$key" <<'EOF'
import json, sys
p, key = sys.argv[1:]; d = json.load(open(p))
for e in d["plugins"]:
    if e["name"] == "che-line-mcp":
        e[key] = "9.9.9"
json.dump(d, open(p, "w"), ensure_ascii=False, indent=2)
EOF
    expect_fail "marketplace $key differs from plugin.json" "differ in $key"
done

# (d)
P=$(fresh); perl -pi -e 's/^- `get_chats`、/- `list_chats`、/' "$P/README.md"; applied "$P/README.md" '- `list_chats`、'
expect_fail "a tool the server does not define" "list_chats is in the README"
P=$(fresh); perl -pi -e 's/、`search_messages` 只/ 只/' "$P/README.md"
expect_fail "a tool missing from the list" "the README lists 6 tools"

# (e)
P=$(fresh); perl -pi -e 's/^echo [0-9.]+ >/echo 0.8.0 >/' "$P/README.md"; applied "$P/README.md" 'echo 0.8.0 >'
expect_fail "manual install records another version" "does not record $DESIRED"
P=$(fresh); perl -pi -e 's|releases/download/v[0-9.]+/|releases/download/v0.8.0/|' "$P/README.md"
expect_fail "manual install downloads another version" "does not download"
P=$(fresh); perl -pi -e 's/現在是 v[0-9.]+/現在是 v0.8.0/' "$P/README.md"; applied "$P/README.md" '現在是 v0.8.0'
expect_fail "the README's text names another version" "names version 0.8.0"
P=$(fresh); perl -pi -e 's/`CheLineMCP` [0-9.]+/`CheLineMCP`/' "$P/CHANGELOG.md"
expect_fail "the CHANGELOG does not name the binary's version" "does not name .CheLineMCP. $DESIRED"

# (g)
P=$(fresh); perl -pi -e 's|~/bin/CheLineMCP --setup|CheLineMCP --setup|g' "$P/README.md"
expect_fail "README drops the permission command" "no longer mentions '~/bin/CheLineMCP --setup'"

# (h)
P=$(fresh); printf '\nSee /Users/someone/notes.\n' >> "$P/README.md"
expect_fail "a home path in the README" "FAIL \(h\)"

# (j)
P=$(fresh); perl -pi -e 's/install che-line-mcp\@che-msg/install che-line-mcp\@psychquant-claude-plugins/' "$P/README.md"
expect_fail "install line names another marketplace" "FAIL \(j\)"
P=$(fresh); perl -pi -e 's/^## LINE 沒有啟動時/## LINE 沒有反應時/' "$P/README.md"; applied "$P/README.md" '## LINE 沒有反應時'
expect_fail "docsUrl anchor matches no heading" "FAIL \(j\)"

# (k)
P=$(fresh); perl -pi -e 's/^exec "\$BINARY" --exports/exec "\$BINARY" --setup/' "$P/$W"; applied "$P/$W" 'exec "$BINARY" --setup'
expect_fail "wrapper asks for the permission" "starts something other than a binary with --exports"
for command in 'open -a LINE' 'security find-generic-password -s x' 'osascript -e beep'; do
    P=$(fresh); MUTANT="$command" perl -pi -e 's/^(BINARY_NAME=.*)$/$1\n[ -n "\$HOME" ] && $ENV{MUTANT}/' "$P/$W"; applied "$P/$W" "&& $command"
    expect_fail "wrapper runs $command" "calls ${command%% *}"
done
P=$(fresh); echo 'export LINE_X=1' | tee -a "$P/lib/startup-error.sh" >> "$SCRATCH/tree/plugins/che-telegram-mcp/lib/startup-error.sh"
expect_fail "both copies of a lib/ file export a variable" "exports a variable"

echo ""
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
