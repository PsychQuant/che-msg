#!/bin/bash
# When /archive-telegram may ignore the archive tool's git warning (PsychQuant/che-msg#151).
#
# spectra-scenario: telegram-chat-archive / Archive in a work tree the git check did not cover / which git warnings are reported
#
# The tool warns when a chat directory is inside a git work tree and names the
# nearest one, links resolved (pinned by ArchiveLocationTests in
# che-telegram-all-mcp). The skill's Step 2 probes only the repository that
# output_dir itself is in, so the warning is settled only when it names that
# repository.
#
# Tests, in a scratch directory with the real git and no Telegram:
#   1. For each layout, the commands Step 2 gives and the work tree the warning
#      names. "Same work tree as Step 2's" holds exactly when git ignores the
#      day file there; in the other layouts git would commit it.
#   2. SKILL.md states that rule in Step 4, keeps the path in Step 2, and
#      reports the other case in Step 7. This reads the text only: it cannot
#      show what Claude does with it.
#
# Usage:
#   bash tests/che-telegram-mcp/test-archive-skill-git-warning.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/plugins/che-telegram-mcp/skills/archive-telegram/SKILL.md"
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

SCRATCH=$(mktemp -d) || exit 1
trap 'rm -rf "${SCRATCH:?}"' EXIT
SCRATCH=$(cd "$SCRATCH" && pwd -P)
mkdir "$SCRATCH/home"
git() { env -i PATH="$PATH" HOME="$SCRATCH/home" LC_ALL=C git "$@"; }
if git -C "$SCRATCH" rev-parse --show-toplevel >/dev/null 2>&1; then
    echo "FAIL [setup] the scratch directory is inside a git work tree; set TMPDIR outside any repository"
    exit 1
fi

# The nearest directory from $1 up, links resolved, that holds a .git.
nearest_tree() {
    local dir
    dir=$(cd "$1" && pwd -P) || return 1
    while [ ! -e "$dir/.git" ]; do
        [ "$dir" = / ] && return 1
        dir=$(dirname "$dir")
    done
    printf '%s\n' "$dir"
}

# $1 = layout, $2 = OUTPUT_ABS, $3 = work tree the warning names, $4 = reported | settled
check_layout() {
    local toplevel verdict warned
    if toplevel=$(git -C "$2" rev-parse --show-toplevel 2>/dev/null); then
        git -C "$2" check-ignore -q "$2/777/2000-01-01.md" && git -C "$2" check-ignore -q "$2/777/media/0/file" \
            || { fail "$1: Step 2 stops, so there is no warning to judge"; return; }
    else
        toplevel=""
    fi
    warned=$(nearest_tree "$2/777")
    [ "$warned" = "$3" ] || fail "$1: the nearest work tree is '$warned', not '$3'"
    verdict=reported
    [ -n "$toplevel" ] && [ "$warned" = "$toplevel" ] && verdict=settled
    [ "$verdict" = "$4" ] && pass "$1: $4" || fail "$1: expected $4, got $verdict"
    echo text > "$2/777/2026-10-11.md"
    if [ -n "$(git -C "$2/777" status --porcelain -uall .)" ]; then
        [ "$4" = reported ] && pass "$1: git would commit the day file" || fail "$1: settled, but git would commit the day file"
    else
        [ "$4" = settled ] && pass "$1: git ignores the day file" || fail "$1: reported, but git ignores the day file"
    fi
}

mkdir -p "$SCRATCH/a/out" "$SCRATCH/a/project/notes"
git init -q "$SCRATCH/a/project"
ln -s ../project/notes "$SCRATCH/a/out/777"
check_layout "chat directory linked into another repository" "$SCRATCH/a/out" "$SCRATCH/a/project" reported

mkdir -p "$SCRATCH/b/out/777"
git init -q "$SCRATCH/b/out/777"
check_layout "repository inside the chat directory, output_dir in none" "$SCRATCH/b/out" "$SCRATCH/b/out/777" reported

mkdir -p "$SCRATCH/c/out/777"
git init -q "$SCRATCH/c"
echo out/ > "$SCRATCH/c/.gitignore"
git init -q "$SCRATCH/c/out/777"
check_layout "repository inside the chat directory, output_dir ignored" "$SCRATCH/c/out" "$SCRATCH/c/out/777" reported

mkdir -p "$SCRATCH/d/out/777"
git init -q "$SCRATCH/d"
echo out/ > "$SCRATCH/d/.gitignore"
check_layout "output_dir ignored by its own repository" "$SCRATCH/d/out" "$SCRATCH/d" settled

# $1 = step number, $2 = what it has to say, $3... = strings one line of that step has to hold
says() {
    local step=$1 what=$2 lines
    shift 2
    lines=$(awk -v s="## Step ${step}：" '/^## /{on = index($0, s) == 1} on' "$SKILL")
    for part in "$@"; do lines=$(printf '%s\n' "$lines" | grep -F -- "$part"); done
    [ -n "$lines" ] && pass "SKILL.md Step $step $what" || fail "SKILL.md Step $step does not say: $what"
}
says 2 "keeps the top level git printed" '記下印出的路徑' '`TOPLEVEL`'
says 4 "ignores the warning only for the work tree Step 2 probed" '`warning`' '`TOPLEVEL`' '完全相同' '其他情形' 'Step 7'
says 7 "reports a work tree Step 2 did not probe" '`warning`' '工作樹' '沒有確認'

echo
if [ "$FAIL" -gt 0 ]; then echo "$FAIL check(s) failed"; exit 1; fi
echo "all checks passed"
