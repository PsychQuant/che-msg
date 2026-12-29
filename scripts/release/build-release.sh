#!/bin/bash
# Build the release assets (PsychQuant/che-msg#40, #114, #62, #207, #112):
# universal CheTelegramAllMCP, telegram-all (the command-line tool of the same
# package), CheTelegramBotMCP, CheSlackMCP, slack-all (the command-line tool of
# the same package) and CheLineMCP, signed and notarized,
# a .mcpb bundle for each package that has an mcpb directory at the release
# commit (only the two Telegram packages have one), and a .sha256
# next to each file. Adapted from che-mcps' che-ical-mcp
# scripts/build-mcpb.sh, for packages sharing one version.
#
# Usage:
#   scripts/release/build-release.sh [--sign-only]
#
# Modes and where they write (the version X comes from CLIBootstrap.swift):
#   full         signed and notarized             .build/dist/vX/            (what gets released)
#   --sign-only  signed, not notarized            .build/dist/vX-sign-only/
#   unsigned     no DEVELOPER_ID and REQUIRE_CODESIGN unset
#                                                 .build/dist/vX-unsigned/
#
# Environment:
#   DEVELOPER_ID, NOTARY_PROFILE  see sign-and-notarize.sh
#   REQUIRE_CODESIGN=1            refuse to build unless signing is set up
#                                 (make release-signed and make sign-check set it)
#   VERSION_CHECK_TIMEOUT         seconds each start of a binary (--version of
#                                 those version_line below names, --help of
#                                 telegram-all) may take (default 20)
#
# Before anything is built: the full mode runs check-versions.sh, including the
# check that tag vX is unused, and requires every tracked file to be committed
# and no untracked or ignored file in a package's Sources or among its
# Package*.swift manifests (SwiftPM compiles those whatever git ignores;
# a .DS_Store aside), because the release must be reproducible from the commit
# its tag will point at; the other modes check consistency only and warn about
# uncommitted changes. Every mode refuses a commit that tracks a symlink
# anywhere in a package. Signing modes also run sign-and-notarize.sh
# --preflight. In every mode, each package's Package.resolved must be tracked
# and present, and every swift build uses exactly its versions
# (--force-resolved-versions).
#
# The .mcpb bundles hold the mcpb files of the commit printed at the start,
# whatever the working tree holds or HEAD becomes; a package with no mcpb
# directory at that commit gets no bundle. Every binary is built and checked
# before any is signed: otool checks that every library they need at launch
# has a system library path, not a Swift back-deployment library, since the
# release ships no library (PsychQuant/che-msg#91), the --version of
# those version_line below names is checked, and telegram-all, which has
# no version of its own, has to print its help (the bot binary has neither). In
# the signing modes that is checked once more on the signed binary,
# so every signed build launches each of those hardened-runtime binaries once.
# Before the full mode writes .build/dist/vX it checks again that HEAD is that
# commit and the tree passes the same gate; an edit made and undone while the
# build runs is not noticed (PsychQuant/che-msg#94). The output directory
# appears only when every file in it is done.

set -euo pipefail

SIGN_ONLY=0
case "${1:-}" in
    "") ;;
    --sign-only) SIGN_ONLY=1 ;;
    *) echo "Usage: $0 [--sign-only]" >&2; exit 2 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Each package with its MCP server, the binary its .mcpb bundle holds.
PACKAGES=(che-telegram-all-mcp:CheTelegramAllMCP che-telegram-bot-mcp:CheTelegramBotMCP che-slack-mcp:CheSlackMCP che-line-mcp:CheLineMCP)
# Every binary that ships. The command-line tools telegram-all and slack-all are
# in no bundle (PsychQuant/che-msg#62, #112).
BINARIES=(che-telegram-all-mcp:CheTelegramAllMCP che-telegram-all-mcp:telegram-all
          che-telegram-bot-mcp:CheTelegramBotMCP
          che-slack-mcp:CheSlackMCP che-slack-mcp:slack-all
          che-line-mcp:CheLineMCP)
# version_line <product> <package>: the line --version of that binary has to
# print; nothing for a binary that has no --version.
version_line() {
    case "$1" in
        CheTelegramAllMCP|CheSlackMCP|CheLineMCP) echo "$2 $X" ;;
        slack-all) echo "$X" ;;
    esac
}

if [[ -n "${DEVELOPER_ID:-}" || "${REQUIRE_CODESIGN:-}" == 1 ]]; then
    if [[ "$SIGN_ONLY" == 1 ]]; then MODE=sign-only; else MODE=full; fi
elif [[ "$SIGN_ONLY" == 1 ]]; then
    MODE=sign-only   # --sign-only means signing; the preflight reports what is missing
else
    MODE=unsigned
fi

for tool in swift lipo otool mcpb shasum git perl unzip cmp; do
    command -v "$tool" >/dev/null 2>&1 || { echo "Error: $tool not found; it is needed to build the release." >&2; exit 1; }
done
VERSION_CHECK_TIMEOUT="${VERSION_CHECK_TIMEOUT:-20}"
[[ "$VERSION_CHECK_TIMEOUT" =~ ^[1-9][0-9]*$ ]] || {
    echo "Error: VERSION_CHECK_TIMEOUT must be a positive integer (got '$VERSION_CHECK_TIMEOUT')." >&2; exit 1; }

X=$(sed -nE 's/^[[:space:]]*public static let version = "([^"]*)".*/\1/p' \
    "$ROOT/che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift" | sort -u)
[[ "$X" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
    echo "Error: CLIBootstrap.swift's version is not a single x.y.z (got '$X')" >&2; exit 1; }
case "$MODE" in
    full) DIST="$ROOT/.build/dist/v$X" ;;
    *)    DIST="$ROOT/.build/dist/v$X-$MODE" ;;
esac

echo "=== build-release: v$X, mode $MODE ==="
echo ""
echo "[1/5] Checking versions..."
# The binary's places only: the plugin is bumped to vX and pinned after the
# build, from the .sha256 files it writes (PsychQuant/che-msg#50).
if [[ "$MODE" == full ]]; then
    "$SCRIPT_DIR/check-versions.sh" --root "$ROOT" --before-build
else
    "$SCRIPT_DIR/check-versions.sh" --root "$ROOT" --before-build --no-tag-check
fi

echo ""
echo "[2/5] Checking the commit and the signing setup..."
COMMIT=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null) || { echo "Error: $ROOT has no commit to build from." >&2; exit 1; }
SOURCE_PATHS=()
for entry in "${PACKAGES[@]}"; do SOURCE_PATHS+=("${entry%%:*}/Sources" ":(glob)${entry%%:*}/Package*.swift"); done
# uncommitted_changes: one line per change to a tracked file, then per file
# git does not track in a package's Sources or among its Package*.swift
# manifests, ignored ones included: SwiftPM compiles those whatever git
# ignores, and reads a Package@swift-6.swift instead of Package.swift.
# .DS_Store (untracked or ignored) is left out; SwiftPM does not compile it, and
# Finder creates it in any folder it shows. Nothing when the tree is
# what the commit holds. The full mode checks this at the start and again
# before the release files appear.
uncommitted_changes() {
    local untracked ignored
    git -C "$ROOT" status --porcelain --untracked-files=no || return
    # quotePath=false: a non-ASCII name stays unquoted, so the .DS_Store filter
    # still matches its end and the list stays readable.
    untracked=$(git -C "$ROOT" -c core.quotePath=false ls-files --others --exclude-standard -- "${SOURCE_PATHS[@]}") || return
    ignored=$(git -C "$ROOT" -c core.quotePath=false ls-files --others --ignored --exclude-standard -- "${SOURCE_PATHS[@]}") || return
    printf '%s\n%s\n' "$untracked" "$ignored" | awk 'NF && !/(^|\/)\.DS_Store$/'
}
CHANGES=$(uncommitted_changes)
if [[ -n "$CHANGES" ]]; then
    if [[ "$MODE" == full ]]; then
        echo "Error: the working tree has uncommitted changes. A release is built from commit ${COMMIT:0:12}," >&2
        echo "       and its tag will point at that commit, so commit, stash or remove these first:" >&2
        sed 's/^/         /' <<<"$CHANGES" >&2
        exit 1
    fi
    echo "  ⚠ uncommitted changes: this build is not what commit ${COMMIT:0:12} would produce."
    echo "    Its binaries are built from the working tree, but its .mcpb bundles hold the"
    echo "    committed manifest.json and PRIVACY.md of that commit."
fi
# Every build uses exactly the dependency versions recorded in the package's
# tracked Package.resolved (PsychQuant/che-msg#92); swift-sdk and
# swift-argument-parser are ranges, so without it the build would use whatever
# this checkout last resolved, and nothing would record it. The file must also be
# on disk: with an earlier .build, a missing file does not fail the build, which
# then uses that earlier resolution.
for entry in "${PACKAGES[@]}"; do
    pkg=${entry%%:*}
    if ! git -C "$ROOT" ls-files --error-unmatch -- "$pkg/Package.resolved" >/dev/null 2>&1; then
        problem="is not tracked"
        remedy="if it holds the versions you mean to release, commit it (git add $pkg/Package.resolved);"
    elif [ ! -f "$ROOT/$pkg/Package.resolved" ]; then
        problem="is missing from the working tree"
        remedy="restore the committed copy (git checkout -- $pkg/Package.resolved);"
    else
        continue
    fi
    echo "Error: $pkg/Package.resolved $problem. The release builds only the dependency versions it records:" >&2
    echo "       $remedy to update the dependencies on purpose," >&2
    echo "       run swift package update in $pkg, run its tests, and commit the file." >&2
    exit 1
done
# A symlink a package tracks is followed by SwiftPM (in Sources or as
# Package.swift) or packed by its target (in mcpb), so a file from outside the
# repository would end up in the release while git stays clean. No mode builds
# a commit that tracks one anywhere in a package.
for entry in "${PACKAGES[@]}"; do
    pkg=${entry%%:*}
    LINKS=""
    # From a file, not a process substitution: a failed ls-tree stops the
    # build instead of reading as "no symlinks".
    TREE=$(mktemp "${TMPDIR:-/tmp}/build-release-tree.XXXXXX")
    git -C "$ROOT" ls-tree -r -z "$COMMIT" -- "$pkg" > "$TREE" ||
        { rm -f "$TREE"; echo "Error: cannot list $pkg at commit ${COMMIT:0:12}" >&2; exit 1; }
    while IFS= read -r -d '' record; do
        if [[ "${record%% *}" == 120000 ]]; then LINKS+="         ${record#*$'\t'}"$'\n'; fi
    done < "$TREE"
    rm -f "$TREE"
    if [[ -n "$LINKS" ]]; then
        echo "Error: $pkg tracks a symlink, which the build would follow, possibly out of the repository:" >&2
        printf '%s' "$LINKS" >&2
        exit 1
    fi
done
echo "  building from commit $COMMIT"
if [[ "$MODE" == unsigned ]]; then
    echo "  ⚠ Not signed: DEVELOPER_ID is unset and REQUIRE_CODESIGN is not 1."
    echo "    This build is for testing only; never release it."
elif [[ "$MODE" == sign-only ]]; then
    "$SCRIPT_DIR/sign-and-notarize.sh" --preflight --sign-only
else
    "$SCRIPT_DIR/sign-and-notarize.sh" --preflight
fi

# Everything is assembled in a private staging directory and moved into place
# at the end, so a failure leaves no partial .build/dist/vX behind.
# .build/release-stage is the fixed staging directory of builds before
# 2026-10-26 (several hundred MB); nothing uses it any more.
rm -rf "$DIST" "$ROOT/.build/release-stage"
mkdir -p "$ROOT/.build"
STAGE=$(mktemp -d "$ROOT/.build/release-stage.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
OUT="$STAGE/dist"
mkdir -p "$OUT"

# Swift 6.4 writes both --arch builds to the same path, so each product is
# copied out right after its own build and its architecture checked
# (che-ical-mcp#238).
build_arch() {
    local pkg=$1 bin=$2 arch=$3 bin_dir archs
    (cd "$ROOT/$pkg" && swift build -c release --force-resolved-versions --arch "$arch" --product "$bin")
    bin_dir=$(cd "$ROOT/$pkg" && swift build -c release --force-resolved-versions --arch "$arch" --product "$bin" --show-bin-path)
    [[ -f "$bin_dir/$bin" ]] || { echo "Error: no $arch build of $bin at $bin_dir/$bin" >&2; exit 1; }
    cp "$bin_dir/$bin" "$STAGE/$bin-$arch"
    archs=$(lipo -archs "$STAGE/$bin-$arch")
    [[ "$archs" == "$arch" ]] || { echo "Error: the $arch build of $bin contains '$archs'" >&2; exit 1; }
}

# check_load_commands <binary> <name>: every library the binary needs at
# launch has a system library path, because the release ships the binary
# alone. A system library path starts with /usr/lib/ or /System/Library/, has
# no ".." component, and is not a Swift back-deployment library
# (/usr/lib/swift/libswiftCompatibility*): macOS 26 has those, older systems
# do not. What went wrong before: with a deployment target older than macOS 26,
# the toolchain links @rpath/libswiftCompatibilitySpan.dylib, and the binary
# still starts on the build machine (PsychQuant/che-msg#91). A weak load
# (LC_LOAD_WEAK_DYLIB) does not stop the binary when the library is missing,
# and is allowed.
check_load_commands() {
    local listing="$STAGE/load-commands-$2" archs slices needed
    # From a file, so a failed otool stops the build instead of reading as
    # "loads nothing".
    otool -l -arch all "$1" > "$listing" 2>&1 || {
        echo "Error: otool cannot list the load commands of $2:" >&2
        tail -n 5 "$listing" | sed 's/^/         /' >&2; exit 1; }
    # One listing per architecture: otool exits 0 for a file it cannot read
    # ("is not an object file").
    archs=$(lipo -archs "$1" | wc -w | tr -d ' ')
    slices=$(grep -c '^Load command 0$' "$listing" || true)
    [[ "$slices" == "$archs" ]] || {
        echo "Error: otool lists load commands for $slices of the $archs architectures in $2:" >&2
        tail -n 5 "$listing" | sed 's/^/         /' >&2; exit 1; }
    # Every dylib load but the weak one: dyld needs the library at launch (a
    # lazy load, where the binary first uses it). The name is everything
    # between "name " and " (offset N)", spaces included.
    needed=$(awk '
        / \(architecture [^ ]+\):$/ { arch = $NF; sub(/\):$/, "", arch) }
        $1 == "cmd" { cmd = $2 }
        $1 == "name" && cmd ~ /^LC_(LOAD|REEXPORT|LOAD_UPWARD|LAZY_LOAD)_DYLIB$/ {
            name = $0; sub(/^[ \t]*name /, "", name); sub(/ \(offset [0-9]+\)$/, "", name)
            if (name !~ /^\/(usr\/lib|System\/Library)\// || name ~ /(^|\/)\.\.(\/|$)/ ||
                name ~ /^\/usr\/lib\/swift\/libswiftCompatibility/)
                print "         " name " (" cmd (arch == "" ? "" : ", " arch) ")" }' "$listing")
    [[ -z "$needed" ]] || {
        echo "Error: $2 loads a library without a system library path, which the release does not ship:" >&2
        printf '%s\n' "$needed" >&2
        echo "       dyld stops it at launch on a Mac without that library, even if it starts on" >&2
        echo "       this one (PsychQuant/che-msg#91)." >&2
        exit 1; }
}

# write_sha256 <file>: <file>.sha256 holds the hash only, as che-mcps' releases do.
write_sha256() { shasum -a 256 "$1" | awk '{print $1}' > "$1.sha256"; }

# check_version <binary> <name> <line>: the binary's --version prints that line.
# It is answered before anything else is done (no TDLib, no Keychain, no
# browser data, no LINE, no network); stdin is closed and perl's alarm bounds
# the run in case one does not. The bot binary has no such flag.
check_version() {
    # The binary has to exit 0 as well: one that prints the version and then
    # crashes, or is killed by the alarm, fails the check.
    local reported status=0 expected=$3
    reported=$(perl -e 'my $t = shift; alarm $t; exec @ARGV or die "exec failed: $!"' \
        -- "$VERSION_CHECK_TIMEOUT" "$1" --version </dev/null 2>&1) || status=$?
    [[ $status -eq 0 && "$reported" == "$expected" ]] || {
        echo "Error: $2 reports \"$reported\" and exits with $status within ${VERSION_CHECK_TIMEOUT}s, expected \"$expected\" and 0" >&2; exit 1; }
}

# check_help <binary> <name>: the command-line tool starts, prints its help and
# exits 0. That opens nothing either. It reports no version, so there is no
# version to disagree with X.
check_help() {
    local said status=0
    said=$(perl -e 'my $t = shift; alarm $t; exec @ARGV or die "exec failed: $!"' \
        -- "$VERSION_CHECK_TIMEOUT" "$1" --help </dev/null 2>&1) || status=$?
    [[ $status -eq 0 && "$said" == *"USAGE: telegram-all"* ]] || {
        echo "Error: $2 does not start: --help exits with $status within ${VERSION_CHECK_TIMEOUT}s, expected 0 and its usage, but got:" >&2
        head -n 5 <<<"$said" | sed 's/^/         /' >&2; exit 1; }
}

# check_starts <binary> <name in messages> <package> <product>: the check this
# product has, if any.
check_starts() {
    local line
    line=$(version_line "$4" "$3")
    if [[ "$4" == telegram-all ]]; then check_help "$1" "$2"
    elif [[ -n "$line" ]]; then check_version "$1" "$2" "$line"
    fi
}

# pack_bundle <package> <server>: pack the mcpb files of commit $COMMIT plus
# the server from $OUT, so nothing left over in <pkg>/mcpb, no uncommitted edit
# and nothing committed since the build started ends up in the bundle, and the
# tracked directory is never written to. -z keeps a name git would quote
# (non-ASCII) as it is. Listed into a file first, so a failed or cut-short
# ls-tree stops the build instead of packing a partial bundle; an empty listing
# means the commit has no <pkg>/mcpb, and the package ships without a bundle
# (che-slack-mcp, che-line-mcp). The Telegram packages' bundles cannot go missing this
# way: check-versions.sh requires their mcpb/manifest.json.
pack_bundle() {
    local pkg=$1 bin=$2 BUNDLE record path sha rel
    git -C "$ROOT" ls-tree -r -z "$COMMIT" -- "$pkg/mcpb" > "$STAGE/tree-$pkg" ||
        { echo "Error: cannot list $pkg/mcpb at commit ${COMMIT:0:12}" >&2; exit 1; }
    if [[ -s "$STAGE/tree-$pkg" ]]; then
        BUNDLE="$STAGE/mcpb-$pkg"
        mkdir -p "$BUNDLE/server"
        while IFS= read -r -d '' record; do
            path=${record#*$'\t'}
            sha=${record%%$'\t'*}; sha=${sha##* }
            rel=${path#"$pkg/mcpb/"}
            [[ "$rel" == server/.gitkeep ]] && continue
            mkdir -p "$BUNDLE/$(dirname "$rel")"
            git -C "$ROOT" cat-file blob "$sha" > "$BUNDLE/$rel"
        done < "$STAGE/tree-$pkg"
        cp "$OUT/$bin" "$BUNDLE/server/$bin"
        mcpb validate "$BUNDLE/manifest.json"
        mcpb pack "$BUNDLE" "$STAGE/$pkg.mcpb"
        cp "$STAGE/$pkg.mcpb" "$OUT/$pkg.mcpb"
        # The files that ship are the ones just signed: the binary in the
        # bundle is byte-identical to the one beside it, and that one verifies.
        unzip -p "$OUT/$pkg.mcpb" "server/$bin" | cmp -s - "$OUT/$bin" || {
            echo "Error: the binary inside $pkg.mcpb differs from $bin" >&2; exit 1; }
        write_sha256 "$OUT/$pkg.mcpb"
    else
        echo "  no $pkg/mcpb at commit ${COMMIT:0:12}: $bin ships without a .mcpb bundle"
    fi
}

# Every binary is built and checked before any is signed, so a wrong build
# of one is never sent to Apple (PsychQuant/che-msg#91).
echo ""
echo "[3/5] Building and checking the binaries..."
for entry in "${BINARIES[@]}"; do
    pkg=${entry%%:*}
    bin=${entry#*:}
    echo ""
    echo "--- $pkg ($bin) ---"
    build_arch "$pkg" "$bin" arm64
    build_arch "$pkg" "$bin" x86_64
    # The per-arch builds left .build/release holding the last one (x86_64);
    # build once more for this machine so run.sh and source builds still work.
    (cd "$ROOT/$pkg" && swift build -c release --force-resolved-versions --product "$bin")
    UNIVERSAL="$STAGE/$bin"
    rm -f "$UNIVERSAL"
    lipo -create "$STAGE/$bin-arm64" "$STAGE/$bin-x86_64" -output "$UNIVERSAL"
    chmod +x "$UNIVERSAL"
    archs=$(lipo -archs "$UNIVERSAL" | tr ' ' '\n' | sort | tr '\n' ' ')
    [[ "$archs" == "arm64 x86_64 " ]] || { echo "Error: $bin has architectures '$archs'" >&2; exit 1; }
    check_load_commands "$UNIVERSAL" "$bin"
    check_starts "$UNIVERSAL" "$bin" "$pkg" "$bin"
done

echo ""
echo "[4/5] Signing and packing..."
for entry in "${BINARIES[@]}"; do
    pkg=${entry%%:*}
    bin=${entry#*:}
    UNIVERSAL="$STAGE/$bin"
    echo ""
    echo "--- $pkg ($bin) ---"
    case "$MODE" in
        full)      "$SCRIPT_DIR/sign-and-notarize.sh" "$UNIVERSAL" ;;
        sign-only) "$SCRIPT_DIR/sign-and-notarize.sh" --sign-only "$UNIVERSAL" ;;
    esac
    # And once more signed: the hardened runtime can stop a binary that ran
    # unsigned (a library it may not load, an entitlement it lacks), so every
    # signed build launches the file that ships at least once.
    if [[ "$MODE" != unsigned ]]; then check_starts "$UNIVERSAL" "the signed $bin" "$pkg" "$bin"; fi
    cp "$UNIVERSAL" "$OUT/$bin"

    # The bundle is the server's; the command-line tools are in none.
    if [[ " ${PACKAGES[*]} " == *" $entry "* ]]; then pack_bundle "$pkg" "$bin"; fi
    if [[ "$MODE" != unsigned ]]; then
        codesign --verify --strict "$OUT/$bin" || { echo "Error: $bin in the release files does not verify" >&2; exit 1; }
    fi
    write_sha256 "$OUT/$bin"
done

# The checkout stays open while the packages build and through the
# notarization waits: a commit, a branch switch or an edit while a later
# package builds reaches its binary while the output still names commit
# $COMMIT. So before anything appears in .build/dist/vX, the full mode checks
# again that HEAD is that commit and the tree clean.
if [[ "$MODE" == full ]]; then
    HEAD_NOW=$(git -C "$ROOT" rev-parse HEAD)
    CHANGES=$(uncommitted_changes)
    if [[ "$HEAD_NOW" != "$COMMIT" || -n "$CHANGES" ]]; then
        echo "Error: the checkout changed while the release was being built from commit ${COMMIT:0:12}:" >&2
        [[ "$HEAD_NOW" == "$COMMIT" ]] || echo "         HEAD is now ${HEAD_NOW:0:12}" >&2
        [[ -z "$CHANGES" ]] || sed 's/^/         /' <<<"$CHANGES" >&2
        echo "       The files may not be what that commit produces, so nothing was written to ${DIST#"$ROOT/"}." >&2
        echo "       Put the checkout back on that commit with a clean tree, and run the build again." >&2
        exit 1
    fi
fi

mkdir -p "$(dirname "$DIST")"
mv "$OUT" "$DIST"

echo ""
echo "[5/5] Release files in ${DIST#"$ROOT/"}, built from commit $COMMIT:"
(cd "$DIST" && for f in *; do [[ "$f" == *.sha256 ]] || printf '  %-28s %s\n' "$f" "$(cat "$f.sha256")"; done)
echo ""
case "$MODE" in
    full)      echo "=== Done: signed and notarized. Next steps are in RELEASING.md (the release targets commit $COMMIT). ==="
               echo "v$X is not released yet: it exists only in ${DIST#"$ROOT/"} until RELEASING.md's step that creates the release. make release-status shows whether it is released." ;;
    sign-only) echo "=== Done: signed, not notarized. Do not release these files. ===" ;;
    unsigned)  echo "=== Done: not signed. Do not release these files. ===" ;;
esac
