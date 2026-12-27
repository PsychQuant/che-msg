#!/bin/bash
# Mutation test for tests/che-archive-instagram/test-plugin-layout.sh (#129): each case breaks one thing in a
# scratch copy, and the layout test has to report it under the right check. The repository is not modified.
# What tests/lib/install_refs.py reports is covered by the mutation tests of the other plugins.
#
# Usage:
#   bash tests/che-archive-instagram/test-plugin-layout-mutations.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/../.." && pwd)"
NAME=che-archive-instagram
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/instagram-mutations-XXXXXX") || exit 1
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || exit 1
trap 'rm -rf "$SCRATCH"' EXIT

PASSED=0
FAILED=0
TREE="$SCRATCH/tree"
P="$TREE/plugins/$NAME"
SKILL="$P/skills/archive-instagram/SKILL.md"
MARKET="$TREE/.claude-plugin/marketplace.json"

fresh() {
    rm -rf "$TREE"
    mkdir -p "$TREE/tests/$NAME" "$TREE/plugins/$NAME" "$TREE/.claude-plugin"
    (cd "$REPO/plugins/$NAME" && tar cf - --exclude .build --exclude .swiftpm .) | tar xf - -C "$P"
    cp "$SCRIPT_DIR/test-plugin-layout.sh" "$TREE/tests/$NAME/"
    cp -R "$REPO/tests/lib" "$TREE/tests/lib"
    cp "$REPO/.claude-plugin/marketplace.json" "$MARKET"
    cp "$REPO/README.md" "$TREE/"
}
expect() {  # $1 = name, $2 = check that has to fail, or "pass"
    local out rc ok=1
    out=$(bash "$TREE/tests/$NAME/test-plugin-layout.sh" 2>&1); rc=$?
    if [ "$2" = pass ]; then [ "$rc" -eq 0 ] || ok=0
    else { [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -qF "FAIL ($2)"; } || ok=0; fi
    if [ "$ok" -eq 1 ]; then echo "  ✓ $1"; PASSED=$((PASSED + 1)); else
        echo "  ✗ $1 (exit $rc, expected $2)"; printf '%s\n' "$out" | sed 's/^/      /'; FAILED=$((FAILED + 1))
    fi
}
swap() {  # $1 = file, $2 = text that has to be there, $3 = replacement (all occurrences)
    FROM="$2" TO="$3" python3 -c '
import os, sys
path = sys.argv[1]; text = open(path, encoding="utf-8").read()
assert os.environ["FROM"] in text, "the text to change is not there: " + os.environ["FROM"]
open(path, "w", encoding="utf-8").write(text.replace(os.environ["FROM"], os.environ["TO"]))' "$1" || FAILED=$((FAILED + 1))
}

echo "test-plugin-layout-mutations.sh (#129)"

fresh; expect "unmodified copy" pass
fresh; mkdir -p "$P/instagram-archive/.build"; echo "/Users/example/x/" > "$P/instagram-archive/.build/log"
expect "build products are not part of the plugin" pass

# (a)
fresh; mkdir "$P/hooks"; echo '{}' > "$P/hooks/hooks.json"; expect "hooks/ added" a
fresh; echo '{}' > "$P/.mcp.json"; expect ".mcp.json added" a
fresh; mkdir "$P/skills/other"; echo x > "$P/skills/other/SKILL.md"; expect "a second skill" a
fresh; swap "$P/.claude-plugin/plugin.json" '"license"' '"hooks": {}, "license"'; expect "plugin.json declares hooks" a
fresh; swap "$P/.claude-plugin/plugin.json" '"version": "' '"version": "9.'; expect "versions differ" a
fresh; swap "$MARKET" "./plugins/$NAME" "./plugins/other"; expect "marketplace source points elsewhere" a
fresh; swap "$MARKET" "\"name\": \"$NAME\"" '"name": "other"'; expect "no marketplace entry" a

# (b) (c)
fresh; rm "$SKILL"
for tag in fm b c e f n o; do expect "skill deleted: ($tag) does not pass" "$tag"; done
fresh; chmod -x "$P/scripts/instagram-archive.sh"; expect "launcher not executable" b
fresh; swap "$SKILL" " --profile '<profile>'" ""; expect "commands without --profile" b
fresh; swap "$SKILL" " --url '<對話網址>'" ""; expect "commands without --url" b
fresh; swap "$SKILL" "--url '<對話網址>' --partner '<確認過的帳號>'" "--url '<對話網址>'"; expect "archive without --partner" b
fresh; swap "$SKILL" "sh\" partner" "sh\" state"; expect "another command of the launcher" b
fresh; printf '\n```bash\nsafari-browser js "1"\n```\n' >> "$SKILL"; expect "safari-browser called directly" b
fresh; swap "$SKILL" '"${CLAUDE_PLUGIN_ROOT}/scripts/' '"./scripts/'; expect "relative path" b
fresh; swap "$SKILL" '${CLAUDE_PLUGIN_ROOT}' '$CLAUDE_PLUGIN_ROOT'; expect "unbraced variable" c
fresh; printf '\nHERE="$(dirname "$0")"\n' >> "$SKILL"; expect "path from \$0" c

# (d)
fresh; printf '\nSee /Users/example/notes/x\n' >> "$P/README.md"; expect "home directory in the README" d
fresh; printf '\n// /Users/example/notes/x\n' >> "$P/scripts/instagram-page.js"; expect "home directory in a script" d

# (e) (f) (n) (fm)
fresh; swap "$SKILL" 'disable-model-invocation: true' $'disable-model-invocation: true\nallowed-tools: Bash(*)'
expect "allowed-tools added" e
fresh; printf '\n!`date`\n' >> "$SKILL"; expect "!\`command\` in the body" e
fresh; swap "$SKILL" 'disable-model-invocation: true' 'disable-model-invocation: false'; expect "Claude may start the skill" f
fresh; swap "$SKILL" 'disable-model-invocation: true' 'disable-model-invocation: "true"'; expect "quoted true" f
fresh; swap "$SKILL" 'name: archive-instagram' 'name: other'; expect "another name" n
fresh; swap "$SKILL" 'name: archive-instagram' 'name: &a archive-instagram'; expect "anchor in the frontmatter" fm

# (o)
fresh; swap "$SKILL" '匯出你的資訊' '匯出'; expect "official export not mentioned" o
fresh; swap "$SKILL" '沒有試過' '試過'; expect "export said to be tried" o
fresh; swap "$SKILL" '沒有查過 Instagram 的使用條款' '查過 Instagram 的使用條款'; expect "terms said to be checked" o
fresh; swap "$SKILL" '沒有在真的 Instagram 頁面上跑過' '在真的 Instagram 頁面上跑過'; expect "skill claims a real run" o
fresh; swap "$P/README.md" '沒有在真的 Instagram 頁面上跑過' '在真的 Instagram 頁面上跑過'; expect "README claims a real run" o
fresh; swap "$SKILL" '使用者確認之後才做' '接著做'; expect "no confirmation before archive" o
fresh; swap "$SKILL" '| 3 | **不完整** |' '| 3 | 完成 |'; expect "exit code 3 reported as done" o

# (j)
fresh; swap "$P/README.md" "install $NAME@che-msg" "install $NAME@other"; expect "install id of another marketplace" j
fresh; swap "$P/README.md" 'marketplace add PsychQuant/che-msg' 'marketplace add PsychQuant/psychquant-claude-plugins'
expect "former marketplace" j

echo
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
