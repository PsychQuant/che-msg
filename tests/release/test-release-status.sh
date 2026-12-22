#!/bin/bash
# scripts/release/release-status.sh names the builds in .build/dist/ that have
# no GitHub release yet (PsychQuant/che-msg#135).
#
# Runs it on scratch checkouts with a fake gh on PATH, which records its
# arguments and answers from a file. Nothing reaches GitHub.
#
# Tests:
#   1. No .build/dist/, an empty one, and one with only -sign-only, -unsigned
#      and other names: one line saying so, exit 0, gh not called.
#   2. Released, not released, draft only, prerelease; two versions at once.
#   3. An unreleased version older than a released one: listed, with the hint
#      to delete its directory. The comparison is by number, not by text.
#   4. gh missing, failing, or answering something else: "cannot tell", exit 2,
#      never "no built version" or "released".
#   5. gh is called once, with a read of the releases, for any number of builds;
#      an answer in several pages is read in full.
#   6. The options, and make release-status.
#
# Usage:
#   bash tests/release/test-release-status.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
STATUS="${STATUS_UNDER_TEST:-$ROOT/scripts/release/release-status.sh}"

FAIL=0
TOTAL=0
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }
test_case() { TOTAL=$((TOTAL + 1)); echo "Test: $1"; }

SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/release-status-XXXXXX") || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
SCRATCH=$(cd "$SCRATCH" && pwd -P)
trap 'rm -rf "$SCRATCH"' EXIT

# make_checkout <name> <gh exit code> <what gh prints> [directory under .build/dist ...]
make_checkout() {
    local base="$SCRATCH/$1" rc=$2 answer=$3 d; shift 3
    mkdir -p "$base/repo" "$base/bin"
    printf '%s\n' "$answer" > "$base/answer"
    printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s/calls"\ncat "%s/answer"\n[ %s = 0 ] || echo "gh: fake failure" >&2\nexit %s\n' \
        "$base" "$base" "$rc" "$rc" > "$base/bin/gh"
    chmod +x "$base/bin/gh"
    for d in "$@"; do mkdir -p "$base/repo/.build/dist/$d"; done
}
# run_status <name> [option ...]: sets OUT and RC.
run_status() {
    local base="$SCRATCH/$1"; shift
    OUT=$(PATH="$base/bin:/usr/bin:/bin" "$STATUS" --root "$base/repo" "$@" 2>&1); RC=$?
}
calls() { if [ -f "$SCRATCH/$1/calls" ]; then wc -l < "$SCRATCH/$1/calls" | tr -d ' '; else echo 0; fi; }
expect_rc() { if [ "$RC" -eq "$1" ]; then pass "exit $1"; else fail "exit $RC, expected $1: $OUT"; fi; }
says() { case "$OUT" in *"$1"*) pass "says: $1" ;; *) fail "does not say '$1': $OUT" ;; esac; }
never_says() { case "$OUT" in *"$1"*) fail "says '$1': $OUT" ;; *) pass "does not say: $1" ;; esac; }
line_of() { printf '%s\n' "$OUT" | grep -F " $1:"; }

RELEASES='[{"tag_name":"v0.10.0","draft":false,"prerelease":false},{"tag_name":"v0.9.0","draft":false,"prerelease":false}]'

# ------------------------------------------------------------- nothing built
# spectra-scenario: release-status / Nothing was built here / directories that are not release builds
test_case "no .build/dist/, an empty one, and one without a vX directory"
make_checkout none 0 "$RELEASES"
make_checkout empty 0 "$RELEASES"; mkdir -p "$SCRATCH/empty/repo/.build/dist"
make_checkout others 0 "$RELEASES" v0.11.0-sign-only v0.11.0-unsigned v0.11 notes
echo text > "$SCRATCH/others/repo/.build/dist/v0.11.0"   # a file, not a build
for name in none empty others; do
    run_status "$name"
    expect_rc 0
    says "no built version in this checkout ($SCRATCH/$name/repo)"
    if [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 1 ]; then pass "$name: one line"; else fail "$name: $OUT"; fi
    if [ "$(calls "$name")" = 0 ]; then pass "$name: gh not called"; else fail "$name: gh was called"; fi
done

# --------------------------------------------------------- built, and released or not
# spectra-scenario: release-status / Built versions are compared with the releases / one line per built version
test_case "a released version"
make_checkout released 0 "$RELEASES" v0.10.0
run_status released
expect_rc 0
says "v0.10.0: released"
says "$SCRATCH/released/repo"

# spectra-scenario: release-status / Built versions are compared with the releases / one line per built version
test_case "a version with no release"
make_checkout unreleased 0 "$RELEASES" v0.11.0
touch -t 202612201030 "$SCRATCH/unreleased/repo/.build/dist/v0.11.0"
run_status unreleased
expect_rc 1
says "v0.11.0: built 2026-12-20 10:30"
says "not released"
says "RELEASING.md"
says "$SCRATCH/unreleased/repo"
never_says "The newer"

# spectra-scenario: release-status / Built versions are compared with the releases / one line per built version
test_case "a version whose release is still a draft"
make_checkout draft 0 '[{"tag_name":"v0.11.0","draft":true,"prerelease":false},{"tag_name":"v0.10.0","draft":false}]' v0.11.0
run_status draft
expect_rc 1
says "not released"
says "draft"

# spectra-scenario: release-status / Built versions are compared with the releases / one line per built version
test_case "a prerelease is published"
make_checkout prerelease 0 '[{"tag_name":"v0.11.0","draft":false,"prerelease":true}]' v0.11.0
run_status prerelease
expect_rc 0

# spectra-scenario: release-status / Built versions are compared with the releases / one line per built version
test_case "no release at all in the repository"
make_checkout first 0 '[]' v0.1.0
run_status first
expect_rc 1
says "v0.1.0: built"

# spectra-scenario: release-status / Built versions are compared with the releases / one line per built version
test_case "two versions, one released, with one call to gh"
make_checkout two 0 "$RELEASES" v0.10.0 v0.11.0 v0.11.0-sign-only
run_status two
expect_rc 1
case "$(line_of v0.10.0)" in *": released"*) pass "v0.10.0 is released" ;; *) fail "v0.10.0: $OUT" ;; esac
case "$(line_of v0.11.0)" in *"not released"*) pass "v0.11.0 is not" ;; *) fail "v0.11.0: $OUT" ;; esac
never_says "sign-only"
if [ "$(calls two)" = 1 ]; then pass "gh called once"; else fail "gh called $(calls two) times"; fi
case "$(cat "$SCRATCH/two/calls" 2>/dev/null)" in
    *" -X"*|*"--method"*|*" -f"*|*" -F"*|*"--input"*) fail "gh was asked to write: $(cat "$SCRATCH/two/calls")" ;;
    "api "*"--paginate"*"repos/PsychQuant/che-msg/releases"*) pass "gh reads every page of the releases" ;;
    *) fail "gh called with: $(cat "$SCRATCH/two/calls" 2>&1)" ;;
esac

# spectra-scenario: release-status / A newer version is already released / numeric order
test_case "an unreleased version older than a released one"
make_checkout skipped 0 "$RELEASES" v0.9.1
run_status skipped
expect_rc 1
says "v0.9.1: built"
says "The newer v0.10.0 is released"
says "delete"

# spectra-scenario: release-status / A newer version is already released / numeric order
test_case "a draft is not a newer released version"
make_checkout newer-draft 0 '[{"tag_name":"v0.12.0","draft":true},{"tag_name":"v0.10.0","draft":false}]' v0.11.0
run_status newer-draft
expect_rc 1
never_says "The newer"

test_case "an answer in two pages, as gh may print them"
make_checkout pages 0 '[{"tag_name":"v0.10.0","draft":false}][{"tag_name":"v0.8.0","draft":false}]' v0.8.0 v0.10.0
run_status pages
expect_rc 0

# --------------------------------------------------------------- cannot tell
# spectra-scenario: release-status / GitHub cannot be asked / answers that are not an answer
test_case "gh missing, failing, or answering something that is not the releases"
make_checkout no-gh 0 "$RELEASES" v0.11.0; rm "$SCRATCH/no-gh/bin/gh"
make_checkout gh-fails 1 "" v0.11.0
make_checkout gh-fails-late 1 "$RELEASES" v0.10.0
make_checkout gh-silent 0 "" v0.11.0
make_checkout gh-html 0 "<html>sign in</html>" v0.11.0
make_checkout gh-object 0 '{"message":"Not Found"}' v0.11.0
make_checkout gh-shape 0 '[{"name":"v0.10.0"}]' v0.10.0
make_checkout gh-draft-text 0 '[{"tag_name":"v0.10.0","draft":"false"}]' v0.10.0
for name in no-gh gh-fails gh-fails-late gh-silent gh-html gh-object gh-shape gh-draft-text; do
    echo "  $name"
    run_status "$name"
    expect_rc 2
    says "cannot tell"
    never_says "no built version"
    never_says ": released"
    never_says "not released"
done
run_status gh-fails; says "gh: fake failure"; says "v0.11.0"

# ------------------------------------------------------------------ options
test_case "options"
OUT=$("$STATUS" --root "" 2>&1); RC=$?; expect_rc 2
OUT=$("$STATUS" --root "$SCRATCH/no-such-directory" 2>&1); RC=$?; expect_rc 2
OUT=$("$STATUS" --publish 2>&1); RC=$?; expect_rc 2
OUT=$("$STATUS" --help 2>&1); RC=$?; expect_rc 0; says "release-status.sh [--root DIR]"

test_case "make release-status"
make_checkout made 0 "$RELEASES" v0.10.0
mkdir -p "$SCRATCH/made/repo/scripts/release"
cp "$ROOT/Makefile" "$SCRATCH/made/repo/"; cp "$STATUS" "$SCRATCH/made/repo/scripts/release/release-status.sh"
OUT=$(PATH="$SCRATCH/made/bin:/usr/bin:/bin" make -C "$SCRATCH/made/repo" release-status 2>&1); RC=$?
expect_rc 0
says "v0.10.0: released"

echo ""
echo "Ran $TOTAL test cases, $FAIL failure(s)."
[ "$FAIL" -eq 0 ]
