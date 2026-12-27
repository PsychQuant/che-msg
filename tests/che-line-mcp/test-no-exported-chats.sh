#!/bin/bash
# No chat exported from LINE is tracked, and git ignores one that lies in the work tree (#207).
#
# A file counts as an export when it is a .txt file and its name starts with [LINE], or its first line is
# a header ("[LINE] ...") or a day of the Mac format ("2026.12.14 星期一"). An export with another ending is
# not found.
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1
FAILURES=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAILURES=$((FAILURES + 1)); }

BOM=$'\xef\xbb\xbf'
is_export() {  # $1 = path in the repository, $2 = first line
    case "$1" in *.[tT][xX][tT]) ;; *) return 1 ;; esac
    case "${1##*/}" in "[LINE]"*) return 0 ;; esac
    LC_ALL=C grep -qE '^(\[LINE\]|[0-9]{4}[./][0-9]{2}[./][0-9]{2}( ?\(?(星期|週|[A-Z][a-z]+day|(月|火|水|木|金|土|日)曜日).*)?$)' <<<"${2#"$BOM"}"
}

is_export "a/[LINE]Group.txt" "x"                    && pass "an export by its name"   || fail "an export by its name"
is_export "a/chat.txt" "[LINE] Chat history"         && pass "an export by its header" || fail "an export by its header"
is_export "a/chat.TXT" "${BOM}2026.12.14 星期一"      && pass "an export by its day"    || fail "an export by its day"
is_export "a/notes.txt" "Notes"                      && fail "another text file"       || pass "another text file"
is_export "a/notes.txt" "2026.12.14 Release notes"   && fail "a note with a date"      || pass "a note with a date"

COUNT=0
while IFS= read -r -d '' file; do
    COUNT=$((COUNT + 1))
    case "$file" in *.[tT][xX][tT]) ;; *) continue ;; esac
    content=$(git show ":0:$file" | tr -d '\000\r'; exit "${PIPESTATUS[0]}") || { fail "cannot be read: $file"; continue; }
    first=${content%%$'\n'*}
    if is_export "$file" "$first"; then fail "tracked, and looks like an exported chat: $file"; fi
done < <(git ls-files -z)
[ "$COUNT" -gt 0 ] && pass "$COUNT tracked files looked at" || fail "no tracked file was listed"

# The rule has to be in the root .gitignore, not in a file of this computer.
for name in "[LINE]Group.txt" "exports/[LINE] a b.txt" "exports/[LINE]Group.TXT"; do
    case "$(git check-ignore -v --no-index "$name")" in
        .gitignore:*) pass "ignored: $name" ;;
        *) fail "not ignored by the repository: $name" ;;
    esac
done
git check-ignore -q --no-index "che-line-mcp/LINE.txt" && fail "ignored: che-line-mcp/LINE.txt" || pass "not ignored: che-line-mcp/LINE.txt"

[ "$FAILURES" -eq 0 ] || { echo "$FAILURES check(s) failed"; exit 1; }
echo "all checks passed"
