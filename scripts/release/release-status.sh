#!/bin/bash
# Which release builds in this checkout have no GitHub release yet
# (PsychQuant/che-msg#135). A finished build is only .build/dist/vX/ on this
# Mac until RELEASING.md's step that creates the release, and nothing else says
# that the release stopped there.
#
# Looks at the directories .build/dist/vX.Y.Z/ of one checkout (.build/ belongs
# to a checkout: a build made in another clone is not seen here) and asks GitHub
# once for the releases. .build/dist/vX-sign-only/ and vX-unsigned/ are never
# released and are left out. It only reads: it makes no release, tag, push or
# file.
#
# Usage:
#   scripts/release/release-status.sh [--root DIR]
#
#   --root DIR       the checkout to look at (default: this script's repository)
#
# Exit: 0 nothing waits for a release; 1 at least one build has no published
#       release (a draft is not published); 2 cannot tell (.build/dist/ cannot
#       be read; python3 or gh missing; gh not logged in, offline, or given an
#       unexpected answer) or a usage error.
#       These are this script's codes: make release-status ends with 2 for 1 too.

set -u
export LC_ALL=C
unset CDPATH   # with it, cd can go to another directory of the same name, and prints where it went

REPOSITORY=PsychQuant/che-msg
ROOT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --root) [ -n "${2:-}" ] || { echo "release-status: --root needs a directory" >&2; exit 2; }
            ROOT=$2; shift 2 ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "release-status: unknown option: $1" >&2; exit 2 ;;
    esac
done
[ -n "$ROOT" ] || ROOT="$(dirname "${BASH_SOURCE[0]}")/../.."
CHECKOUT=$(cd "$ROOT" 2>/dev/null && pwd -P) || { echo "release-status: cannot enter $ROOT" >&2; exit 2; }

# A directory that cannot be read may hold a build, so it is not "no built version".
cannot_look() {
    echo "? cannot tell whether a version is built: $1 cannot be read" >&2
    exit 2
}
there() { [ -e "$1" ] || [ -L "$1" ]; }
BUILD="$CHECKOUT/.build"
if there "$BUILD" && ! [ -x "$BUILD/" ]; then cannot_look "$BUILD"; fi
if there "$BUILD/dist" && ! { [ -x "$BUILD/dist/" ] && ls "$BUILD/dist/" >/dev/null 2>&1; }; then
    cannot_look "$BUILD/dist"
fi

VERSION='^v[0-9]+\.[0-9]+\.[0-9]+$'
BUILT=()
for dir in "$CHECKOUT"/.build/dist/v*/; do
    name=$(basename "$dir")
    if [ -d "$dir" ] && [[ "$name" =~ $VERSION ]]; then BUILT+=("$name"); fi
done
if [ ${#BUILT[@]} -eq 0 ]; then
    echo "no built version in this checkout ($CHECKOUT)"
    exit 0
fi

cannot_tell() {
    echo "? cannot tell whether ${BUILT[*]} in $CHECKOUT/.build/dist is released: $1" >&2
    exit 2
}

python3 -I -c '' >/dev/null 2>&1 || cannot_tell "python3 is not installed or does not run"
command -v gh >/dev/null 2>&1 || cannot_tell "gh is not installed"
ANSWER=$(gh api --hostname github.com --paginate "repos/$REPOSITORY/releases?per_page=100" </dev/null) ||
    cannot_tell "gh could not list the releases of $REPOSITORY"

# One line "<version> published" or "<version> draft" per release. gh prints
# the pages as one array or as several in a row. Anything else is no answer.
RELEASES=$(printf '%s' "$ANSWER" | python3 -I -c '
import json, sys
text, decoder, position, pages = sys.stdin.read().strip(), json.JSONDecoder(), 0, 0
while position < len(text):
    page, position = decoder.raw_decode(text, position)
    while position < len(text) and text[position].isspace():
        position += 1
    if not isinstance(page, list):
        sys.exit(1)
    pages += 1
    for release in page:
        tag, draft = release["tag_name"], release["draft"]
        if not isinstance(tag, str) or not isinstance(draft, bool):
            sys.exit(1)
        print(tag, "draft" if draft else "published")
sys.exit(0 if pages else 1)' 2>/dev/null) || cannot_tell "GitHub did not answer with a list of releases"

has() { printf '%s\n' "$RELEASES" | grep -xF "$1" >/dev/null; }

# Versions compared number by number, so v0.10.0 comes after v0.9.0.
by_number() { sort -t. -k1.2,1n -k2,2n -k3,3n; }
NEWEST=$(printf '%s\n' "$RELEASES" | sed -nE 's/^(v[0-9]+\.[0-9]+\.[0-9]+) published$/\1/p' | by_number | tail -1)

WAITING=0
for version in $(printf '%s\n' "${BUILT[@]}" | by_number); do
    if has "$version published"; then
        echo "✓ $version: released (built in $CHECKOUT/.build/dist/$version)"
        continue
    fi
    WAITING=1
    built=$(/usr/bin/stat -f %Sm -t '%Y-%m-%d %H:%M' "$CHECKOUT/.build/dist/$version" 2>/dev/null) || built="(time unknown)"
    draft=""
    if has "$version draft"; then draft=" (GitHub has only a draft)"; fi
    echo "✗ $version: built $built in $CHECKOUT/.build/dist/$version, not released$draft"
    if [ -n "$NEWEST" ] && [ "$(printf '%s\n' "$version" "$NEWEST" | by_number | tail -1)" = "$NEWEST" ]; then
        echo "    The newer $NEWEST is released. If $version is not meant to be released, delete its directory."
    fi
done
[ "$WAITING" = 0 ] && exit 0
echo "To release, continue in RELEASING.md at the step that creates the release."
exit 1
