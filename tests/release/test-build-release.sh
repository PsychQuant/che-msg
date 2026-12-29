#!/bin/bash
# scripts/release/build-release.sh and the root Makefile (PsychQuant/che-msg#40,
# #114).
#
# Runs the release scripts in a scratch copy of the repository with a fake
# `swift` and `mcpb` and the fake signing tools from lib/. The fake swift
# copies small Mach-O programs (compiled here with cc for arm64 and x86_64)
# instead of building, and writes both architectures to the same path, as
# Swift 6.4 does; real lipo, file and zip inspect the results. The fake
# codesign marks what it signs, so the tests can tell a signed file from an
# unsigned copy. Nothing is signed, nothing reaches the network, and the real
# Keychain is never read.
#
# Tests:
#   1. DEVELOPER_ID unset, signing required: refused before any build.
#   2. NOTARY_PROFILE unset, full mode: refused before any build.
#   3. Versions disagree: refused before any build, naming the place, in the
#      full mode, with --sign-only and unsigned.
#   4. Tag vX already on origin, full mode: refused before any build.
#   5. Full mode: each of the six binaries is built for arm64 and x86_64,
#      combined, and built once more for the host; all are
#      signed with hardened runtime and notarized; .build/dist/vX holds exactly
#      the release files (the binaries, the two Telegram .mcpb bundles,
#      and a .sha256 for each), the binaries in it are the signed ones and equal
#      the ones inside the .mcpb bundles, which hold the manifest, PRIVACY.md
#      and the binary only; each .sha256 is its file's hash; the commit is
#      printed; the staging directory is removed.
#   6. A telegram-all binary that reports another version, or never answers
#      --version: refused before anything is signed, nothing in dist; another
#      version also in --sign-only and unsigned mode. One that reports another
#      version once signed: refused after signing, in the full mode and with
#      --sign-only, nothing in dist (#94). One that prints the version and then
#      exits non-zero: refused, naming the status.
#   7. A per-arch build that has the wrong architecture: refused.
#   8. --sign-only without NOTARY_PROFILE: signed, never notarized, written to
#      .build/dist/vX-sign-only, even though tag vX exists.
#   9. --sign-only without DEVELOPER_ID: refused before any build.
#  10. No DEVELOPER_ID and signing not required: an unsigned build in
#      .build/dist/vX-unsigned, with a warning.
#  11. Full mode refuses an uncommitted change to a tracked file, an untracked
#      file in a package's Sources, an untracked or ignored Package@swift-*.swift
#      and an ignored file in Sources (not a .DS_Store, untracked or ignored,
#      also under a non-ASCII folder, which is named unquoted), before
#      building; --sign-only builds a dirty tree with a warning. A symlink
#      tracked in a package's Sources, as its Package.swift, or in its mcpb
#      directory is refused before building in every mode (#94).
#  12. The second notarization fails: no .build/dist/vX is left; a stale file
#      in .build/dist/vX before a successful run is gone after it.
#  13. mcpb missing: refused before any build.
#  14. make release-signed / make sign-check with DEVELOPER_ID unset: refused
#      before build-release.sh runs; with the variables set, sign-check signs
#      without notarizing and release-signed notarizes; plain make prints the
#      targets and runs nothing; make check-pins checks consistency only;
#      make check-sha256 refuses sha256 pins that are not the build's and
#      passes once they are set from .build/dist/vX (#50).
#  15. Every swift build uses --force-resolved-versions; a Package.resolved
#      that is on disk but untracked, or tracked but missing from the working
#      tree, is refused before any build (#92).
#  16. The bundles hold the commit's mcpb files (#94): a non-ASCII name under
#      mcpb is packed under its real name; a dirty tree's --sign-only and
#      unsigned bundles hold the committed PRIVACY.md, and the warning says
#      they hold the committed manifest; a commit made during a --sign-only
#      build does not reach its bundles.
#  17. The checkout changes during a full build (a commit, an edit to a tracked
#      file, an untracked file in Sources), while the bot package builds or
#      during the first notarization: refused after every notarization,
#      naming the change, with no .build/dist/vX and no staging left (#94).
#  18. A git ls-tree that starts listing and then fails, for the symlink scan
#      or for packing: refused, nothing in dist, no temporary file left (#94).
#  19. che-slack-mcp (#114) and che-line-mcp (#207), each: a package with no
#      mcpb directory at the commit gets no .mcpb bundle and no error, in every
#      mode, and an untracked mcpb directory is not packed; a server that
#      reports another version, or never answers --version, is refused before
#      signing, and one that reports another version once signed is refused
#      after signing; its Package.resolved, its Sources and a symlink in it are
#      checked like the Telegram packages'; a server version that disagrees
#      with X stops the build before anything is built, and a wrapper that
#      still pins the previous version does not (#107: it is pinned after).
#      The slack-all command-line tool (#112) answers --version with X alone:
#      another version, any other line, no answer, and another version once
#      signed are refused in the same way.
#  20. A binary that needs, at launch, a library without a system library path
#      (#91):
#      @rpath/libswiftCompatibilitySpan.dylib loaded with LC_LOAD_DYLIB, though
#      the binary starts on this machine and answers --version, by telegram-all
#      in the full mode, with --sign-only and unsigned, by the bot binary, by
#      slack-all, by CheLineMCP (the last one built), and by the x86_64 slice alone of the bot binary; the same library re-exported
#      (LC_REEXPORT_DYLIB) by telegram-all; and, in the bot binary,
#      @rpath/libswiftCompatibility56.dylib, an absolute path outside
#      /usr/lib and /System/Library (with a space in it), an @loader_path
#      library, /usr/lib/swift/libswiftCompatibilitySpan.dylib (the install
#      name of the toolchain's copy) and /usr/lib/../../tmp/libclimb.dylib.
#      Each is refused before anything is signed or notarized, also
#      when only the bot binary needs one, naming each library with its load
#      command and architecture, and nothing is in dist. Binaries that load
#      the library weakly are released. An otool that fails, or lists no load
#      commands and exits 0, stops the build before anything is signed.
#
#  21. The telegram-all command-line tool (#62): one that does not start, or
#      exits non-zero after its help, is refused before anything is signed, in
#      every mode; one that does not start once signed is refused after signing;
#      nothing is in dist.
#
# In 1 to 20 "a telegram-all binary" is the server CheTelegramAllMCP.
#
# Usage:
#   bash tests/release/test-build-release.sh
#
# Exit: 0 on all pass, 1 on any failure. Needs cc (Xcode Command Line Tools).

set -u
# Expected listings are in C collation; the maintainer's shell is usually UTF-8.
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$ROOT/tests/release/lib/fake_signing_tools.sh"

FAIL=0
TOTAL=0
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }
test_case() { TOTAL=$((TOTAL + 1)); echo "Test: $1"; }

SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/build-release-XXXXXX") || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
# The scripts under test create temp files; keep them inside the scratch directory.
export TMPDIR="$SCRATCH/tmp"
mkdir -p "$TMPDIR"
trap 'rm -rf "$SCRATCH"' EXIT

X=$(git -C "$ROOT" show HEAD:che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift |
    sed -nE 's/^[[:space:]]*public static let version = "([^"]*)".*/\1/p')
[ -n "$X" ] || { echo "ERROR: cannot read the version at HEAD" >&2; exit 1; }

# Thin Mach-O programs standing in for the built products. All servers but
# the bot, and slack-all, answer --version like the real binaries (NAME is what
# comes before the version); the ones named Hang never answer.
PROGS="$SCRATCH/progs"; mkdir -p "$PROGS"
cat > "$PROGS/all.c" <<'EOF'
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#ifndef EXIT
#define EXIT 0
#endif
int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "--version") == 0) {
        if (HANG) { sleep(300); }
        printf("%s%s\n", NAME, VERSION);
        fflush(stdout);
    }
    return EXIT;
}
EOF
printf 'int main(void) { return 0; }\n' > "$PROGS/bot.c"
# The telegram-all command-line tool, as far as the build runs it: its help.
cat > "$PROGS/cli.c" <<'EOF'
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc != 2 || strcmp(argv[1], "--help") != 0) { return 64; }
    printf("OVERVIEW: stand-in\n\n%s\n", USAGE);
    return EXIT;
}
EOF
# A stand-in for Swift's back-deployment library, with the install name the
# toolchain links (#91). The programs that load it find it through an rpath,
# as the real binaries find it in /usr/lib/swift on a build machine with
# macOS 26 or later, so they start here and pass the --version check.
# The other libraries stand in for what else has no system library path:
# another back-deployment library, an absolute path outside the system (with a
# space, so the whole name has to be read) and one next to the binary.
mkdir -p "$PROGS/swiftlib" "$PROGS/other libs"
printf 'int stand_in(void) { return 1; }\n' > "$PROGS/swiftlib/stand_in.c"
make_dylib() { cc -arch arm64 -arch x86_64 -dynamiclib -install_name "$1" -o "$2" "$PROGS/swiftlib/stand_in.c" ||
    { echo "ERROR: cc cannot build a dylib" >&2; exit 1; }; }
make_dylib @rpath/libswiftCompatibilitySpan.dylib "$PROGS/swiftlib/libswiftCompatibilitySpan.dylib"
make_dylib @rpath/libswiftCompatibility56.dylib "$PROGS/swiftlib/libswiftCompatibility56.dylib"
# ld drops a doubled slash from an install name (TMPDIR often ends in /).
OTHER_LIB="$(cd "$PROGS/other libs" && pwd -P)/libextra.dylib"
make_dylib "$OTHER_LIB" "$OTHER_LIB"
make_dylib @loader_path/libnext.dylib "$PROGS/swiftlib/libnext.dylib"
# Under /usr/lib but not a system library: the install name the toolchain's own
# copy of the back-deployment library has, and a path that climbs out.
make_dylib /usr/lib/swift/libswiftCompatibilitySpan.dylib "$PROGS/swiftlib/libswiftCompatibilitySpan-abs.dylib"
make_dylib /usr/lib/../../tmp/libclimb.dylib "$PROGS/swiftlib/libclimb.dylib"
NEEDS_SPAN=("-Wl,-rpath,$PROGS/swiftlib" "$PROGS/swiftlib/libswiftCompatibilitySpan.dylib")
REEXPORTS_SPAN=("-Wl,-rpath,$PROGS/swiftlib" "-Wl,-reexport_library,$PROGS/swiftlib/libswiftCompatibilitySpan.dylib")
WEAK_SPAN=("-Wl,-weak_library,$PROGS/swiftlib/libswiftCompatibilitySpan.dylib")
NEEDS_OTHERS=("-Wl,-rpath,$PROGS/swiftlib" "$PROGS/swiftlib/libswiftCompatibility56.dylib"
              "$OTHER_LIB" "$PROGS/swiftlib/libnext.dylib"
              "$PROGS/swiftlib/libswiftCompatibilitySpan-abs.dylib" "$PROGS/swiftlib/libclimb.dylib")
for arch in arm64 x86_64; do
    ALL=-DNAME='"che-telegram-all-mcp "' SLACK=-DNAME='"che-slack-mcp "' LINE=-DNAME='"che-line-mcp "' SLACK_ALL=-DNAME='""'
    if ! { cc -arch "$arch" "$ALL" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/CheTelegramAllMCP-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$ALL" -DHANG=0 -DVERSION="\"0.0.1\"" -o "$PROGS/WrongVersion-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$ALL" -DHANG=1 -DVERSION="\"$X\"" -o "$PROGS/Hang-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$ALL" -DHANG=0 -DEXIT=3 -DVERSION="\"$X\"" -o "$PROGS/FailsAfterVersion-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$ALL" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/AllNeedsSpan-$arch" "$PROGS/all.c" "${NEEDS_SPAN[@]}" &&
           cc -arch "$arch" "$ALL" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/AllWeakSpan-$arch" "$PROGS/all.c" "${WEAK_SPAN[@]}" &&
           cc -arch "$arch" "$ALL" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/AllReexportsSpan-$arch" "$PROGS/all.c" "${REEXPORTS_SPAN[@]}" &&
           cc -arch "$arch" "$SLACK" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/CheSlackMCP-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$SLACK" -DHANG=0 -DVERSION="\"0.0.1\"" -o "$PROGS/SlackWrongVersion-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$SLACK" -DHANG=1 -DVERSION="\"$X\"" -o "$PROGS/SlackHang-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$SLACK_ALL" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/slack-all-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$SLACK_ALL" -DHANG=0 -DVERSION="\"0.0.1\"" -o "$PROGS/SlackAllWrongVersion-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" -DNAME='"slack-all "' -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/SlackAllOtherLine-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$SLACK_ALL" -DHANG=1 -DVERSION="\"$X\"" -o "$PROGS/SlackAllHang-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$SLACK_ALL" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/SlackAllNeedsSpan-$arch" "$PROGS/all.c" "${NEEDS_SPAN[@]}" &&
           cc -arch "$arch" "$LINE" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/CheLineMCP-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$LINE" -DHANG=0 -DVERSION="\"0.0.1\"" -o "$PROGS/LineWrongVersion-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$LINE" -DHANG=1 -DVERSION="\"$X\"" -o "$PROGS/LineHang-$arch" "$PROGS/all.c" &&
           cc -arch "$arch" "$LINE" -DHANG=0 -DVERSION="\"$X\"" -o "$PROGS/LineNeedsSpan-$arch" "$PROGS/all.c" "${NEEDS_SPAN[@]}" &&
           cc -arch "$arch" -DEXIT=0 -DUSAGE='"USAGE: telegram-all <subcommand>"' -o "$PROGS/telegram-all-$arch" "$PROGS/cli.c" &&
           cc -arch "$arch" -DEXIT=6 -DUSAGE='"USAGE: telegram-all <subcommand>"' -o "$PROGS/CliFails-$arch" "$PROGS/cli.c" &&
           cc -arch "$arch" -DEXIT=0 -DUSAGE='"nothing of use"' -o "$PROGS/CliOther-$arch" "$PROGS/cli.c" &&
           cc -arch "$arch" -o "$PROGS/CheTelegramBotMCP-$arch" "$PROGS/bot.c" &&
           cc -arch "$arch" -o "$PROGS/BotNeedsSpan-$arch" "$PROGS/bot.c" "${NEEDS_SPAN[@]}" &&
           cc -arch "$arch" -o "$PROGS/BotWeakSpan-$arch" "$PROGS/bot.c" "${WEAK_SPAN[@]}" &&
           cc -arch "$arch" -o "$PROGS/BotNeedsOthers-$arch" "$PROGS/bot.c" "${NEEDS_OTHERS[@]}"; }; then
        echo "ERROR: cc cannot build for $arch" >&2; exit 1
    fi
done
cp "$PROGS/CheTelegramBotMCP-arm64" "$PROGS/BotNeedsSpanX86-arm64"
cp "$PROGS/BotNeedsSpan-x86_64" "$PROGS/BotNeedsSpanX86-x86_64"

PINNED=(
    che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/CLIBootstrap.swift
    che-telegram-bot-mcp/Sources/CheTelegramBotMCPCore/Server.swift
    plugins/che-telegram-mcp/bin/che-telegram-all-mcp-wrapper.sh
    plugins/che-telegram-mcp/bin/che-telegram-bot-mcp-wrapper.sh
    CLAUDE.md
    plugins/che-telegram-mcp/README.md
    che-telegram-all-mcp/CHANGELOG.md
    che-telegram-bot-mcp/CHANGELOG.md
    plugins/che-telegram-mcp/CHANGELOG.md
    plugins/che-slack-mcp/CHANGELOG.md
    plugins/che-telegram-mcp/.claude-plugin/plugin.json
    .claude-plugin/marketplace.json
    che-telegram-all-mcp/mcpb/manifest.json
    che-telegram-all-mcp/mcpb/PRIVACY.md
    che-telegram-all-mcp/mcpb/server/.gitkeep
    che-telegram-bot-mcp/mcpb/manifest.json
    che-telegram-bot-mcp/mcpb/PRIVACY.md
    che-telegram-bot-mcp/mcpb/server/.gitkeep
    che-telegram-all-mcp/Package.resolved
    che-telegram-bot-mcp/Package.resolved
    che-slack-mcp/Sources/CheSlackMCPCore/Server.swift
    che-slack-mcp/Sources/slack-all/main.swift
    che-slack-mcp/CHANGELOG.md
    che-slack-mcp/Package.resolved
    plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh
    plugins/che-slack-mcp/README.md
    plugins/che-slack-mcp/.claude-plugin/plugin.json
    che-line-mcp/Sources/CheLineMCPCore/Server.swift
    che-line-mcp/CHANGELOG.md
    che-line-mcp/Package.resolved
    plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
    plugins/che-line-mcp/README.md
    plugins/che-line-mcp/CHANGELOG.md
    plugins/che-line-mcp/.claude-plugin/plugin.json
)

# make_repo <name> [variant]: a scratch repository with the release scripts
# under test, the pinned files from HEAD, a bare origin, fake tools in
# <repo>/../fakebin and a call log in <repo>/../calls. Prints the repo path.
#   variant: wrong-version  the telegram-all build reports 0.0.1
#            hang-version   the telegram-all build never answers --version
#            fails-after-version  it prints the right version, then exits 3
#            same-arch      every build is arm64, whatever --arch says
#            signed-wrong-version  signing turns the telegram-all binary into
#                           one that reports 0.0.1, as a binary that runs
#                           unsigned but not under the hardened runtime would
#                           answer wrongly once signed
#            slack-wrong-version, slack-hang-version, slack-signed-wrong-version
#                           the same for the CheSlackMCP build
#            line-wrong-version, line-hang-version, line-signed-wrong-version
#                           the same for the CheLineMCP build
#            slack-all-wrong-version, slack-all-hang-version,
#            slack-all-signed-wrong-version  the same for the slack-all build
#            slack-all-other-line  slack-all answers "slack-all X"
#            cli-fails, cli-other  the telegram-all command-line tool exits 6
#                           after its help, or answers --help with something else
#            cli-signed-fails  signing turns it into one that exits 6
#            all-needs-span  the telegram-all build loads
#                           @rpath/libswiftCompatibilitySpan.dylib, not weakly
#            bot-needs-span  the bot build does
#            line-needs-span, slack-all-needs-span  the CheLineMCP or the
#                           slack-all build does
#            bot-x86-needs-span  only the x86_64 build of the bot binary does
#            all-reexports-span  the telegram-all build re-exports it
#            bot-needs-others  the bot build loads
#                           @rpath/libswiftCompatibility56.dylib, a library by an
#                           absolute path outside the system, an @loader_path
#                           one, /usr/lib/swift/libswiftCompatibilitySpan.dylib
#                           and /usr/lib/../../tmp/libclimb.dylib
#            weak-span      both builds load it weakly
# FAKE_MODE, when set, is passed to the fake signing tools.
make_repo() {
    local base="$SCRATCH/$1" repo="$SCRATCH/$1/repo" f all_prog=CheTelegramAllMCP bot_prog=CheTelegramBotMCP slack_prog=CheSlackMCP line_prog=CheLineMCP slack_all_prog=slack-all cli_prog=telegram-all same_arch=0
    local signed_bin="" signed_prog=""
    case "${2:-}" in
        wrong-version) all_prog=WrongVersion ;;
        hang-version) all_prog=Hang ;;
        fails-after-version) all_prog=FailsAfterVersion ;;
        same-arch) same_arch=1 ;;
        signed-wrong-version) signed_bin=CheTelegramAllMCP; signed_prog=WrongVersion ;;
        slack-wrong-version) slack_prog=SlackWrongVersion ;;
        slack-hang-version) slack_prog=SlackHang ;;
        slack-signed-wrong-version) signed_bin=CheSlackMCP; signed_prog=SlackWrongVersion ;;
        line-wrong-version) line_prog=LineWrongVersion ;;
        line-hang-version) line_prog=LineHang ;;
        line-signed-wrong-version) signed_bin=CheLineMCP; signed_prog=LineWrongVersion ;;
        line-needs-span) line_prog=LineNeedsSpan ;;
        slack-all-wrong-version) slack_all_prog=SlackAllWrongVersion ;;
        slack-all-other-line) slack_all_prog=SlackAllOtherLine ;;
        slack-all-hang-version) slack_all_prog=SlackAllHang ;;
        slack-all-signed-wrong-version) signed_bin=slack-all; signed_prog=SlackAllWrongVersion ;;
        slack-all-needs-span) slack_all_prog=SlackAllNeedsSpan ;;
        cli-fails) cli_prog=CliFails ;;
        cli-other) cli_prog=CliOther ;;
        cli-signed-fails) signed_bin=telegram-all; signed_prog=CliFails ;;
        all-needs-span) all_prog=AllNeedsSpan ;;
        bot-needs-span) bot_prog=BotNeedsSpan ;;
        bot-x86-needs-span) bot_prog=BotNeedsSpanX86 ;;
        all-reexports-span) all_prog=AllReexportsSpan ;;
        bot-needs-others) bot_prog=BotNeedsOthers ;;
        weak-span) all_prog=AllWeakSpan; bot_prog=BotWeakSpan ;;
    esac
    mkdir -p "$repo/scripts/release" "$base/swiftbin"
    for f in "${PINNED[@]}"; do
        mkdir -p "$repo/$(dirname "$f")"
        git -C "$ROOT" show "HEAD:$f" > "$repo/$f" || exit 1
    done
    cp "$ROOT"/scripts/release/* "$repo/scripts/release/"
    cp "$ROOT/Makefile" "$repo/Makefile"
    echo "left over from an older build" > "$repo/che-telegram-all-mcp/mcpb/stale.mcpb"
    # Independent of the machine's git setup: no global excludes (a global
    # .DS_Store rule would hide the untracked case) and quoted paths.
    git -C "$repo" init -q && git -C "$repo" config core.excludesFile /dev/null &&
        git -C "$repo" config core.quotePath true &&
        git -C "$repo" add -A . ':!che-telegram-all-mcp/mcpb/stale.mcpb' &&
        git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q -m base || exit 1
    git clone -q --bare "$repo" "$base/origin.git" && git -C "$repo" remote add origin "$base/origin.git" || exit 1
    : > "$base/calls"
    make_fake_signing_tools "$base/fakebin" "$base/calls" "${FAKE_MODE:-}"
    mv "$base/fakebin/xcrun" "$base/fakebin/xcrun-fake"
    cat > "$base/fakebin/xcrun" <<EOF
#!/bin/bash
if [ "\$1 \$2" = "notarytool submit" ] && [ -x "$base/hook-notarize" ]; then "$base/hook-notarize"; rm -f "$base/hook-notarize"; fi
exec "$base/fakebin/xcrun-fake" "\$@"
EOF
    chmod +x "$base/fakebin/xcrun"
    if [ -n "$signed_bin" ]; then
        mv "$base/fakebin/codesign" "$base/fakebin/codesign-fake"
        cat > "$base/fakebin/codesign" <<EOF
#!/bin/bash
for last; do :; done
case " \$* " in
    *" --force "*) if [ "\${last##*/}" = $signed_bin ]; then
        lipo -create "$PROGS/$signed_prog-arm64" "$PROGS/$signed_prog-x86_64" -output "\$last"; fi ;;
esac
exec "$base/fakebin/codesign-fake" "\$@"
EOF
        chmod +x "$base/fakebin/codesign"
    fi
    cat > "$base/fakebin/swift" <<EOF
#!/bin/bash
echo "swift \$*" >> "$base/calls"
arch=""; product=""; show=0
while [ \$# -gt 0 ]; do
    case "\$1" in
        --arch) arch=\$2; shift ;;
        --product) product=\$2; shift ;;
        --show-bin-path) show=1 ;;
    esac
    shift
done
if [ "\$product" = CheTelegramBotMCP ] && [ -x "$base/hook" ]; then "$base/hook"; rm -f "$base/hook"; fi
if [ \$show = 1 ]; then echo "$base/swiftbin"; exit 0; fi
[ -z "\$arch" ] && arch=arm64             # a build without --arch is for the host
[ $same_arch = 1 ] && arch=arm64
src=$bot_prog; [ "\$product" = CheTelegramAllMCP ] && src=$all_prog; [ "\$product" = CheSlackMCP ] && src=$slack_prog; [ "\$product" = CheLineMCP ] && src=$line_prog; [ "\$product" = slack-all ] && src=$slack_all_prog; [ "\$product" = telegram-all ] && src=$cli_prog
cp "$PROGS/\$src-\$arch" "$base/swiftbin/\$product"
EOF
    cat > "$base/fakebin/mcpb" <<EOF
#!/bin/bash
echo "mcpb \$*" >> "$base/calls"
if [ "\$1" = pack ]; then ( cd "\$2" && zip -qrX "\$3" . ); fi
exit 0
EOF
    chmod +x "$base/fakebin/swift" "$base/fakebin/mcpb"
    echo "$repo"
}

# The --version timeout for the fake binaries, which answer at once. 3 s was
# too short on a loaded machine: a freshly written binary can take seconds to
# start (seen with the third binary added in #114), and the alarm then fails
# a build that is fine. The binaries that never answer still fail within it.
TEST_VERSION_TIMEOUT=10

# build <repo> [env assignments...] -- [args...]: runs build-release.sh; sets OUT and RC.
build() {
    local repo=$1; shift
    local envs=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
    shift
    OUT=$(cd "$repo" && env -u DEVELOPER_ID -u NOTARY_PROFILE -u REQUIRE_CODESIGN \
        PATH="$repo/../fakebin:/usr/bin:/bin:/usr/sbin:/sbin" ${envs[@]+"${envs[@]}"} \
        VERSION_CHECK_TIMEOUT=$TEST_VERSION_TIMEOUT bash scripts/release/build-release.sh "$@" 2>&1); RC=$?
}
# run_make <repo> [env assignments...] -- <target...>: sets OUT and RC.
run_make() {
    local repo=$1; shift
    local envs=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
    shift
    OUT=$(cd "$repo" && env -u DEVELOPER_ID -u NOTARY_PROFILE -u REQUIRE_CODESIGN \
        PATH="$repo/../fakebin:/usr/bin:/bin:/usr/sbin:/sbin" ${envs[@]+"${envs[@]}"} \
        make "$@" 2>&1); RC=$?
}
# during_build <repo> <command>: the fake swift runs <command> once, right
# before the bot package is built: after telegram-all was built and checked,
# before anything is signed, as an edit while the build runs would be.
during_build() { printf '#!/bin/bash\n%s\n' "$2" > "$1/../hook"; chmod +x "$1/../hook"; }
# during_notarization <repo> <command>: the fake xcrun runs <command> once, at
# the first notarization submission, as an edit during that wait would be.
during_notarization() { printf '#!/bin/bash\n%s\n' "$2" > "$1/../hook-notarize"; chmod +x "$1/../hook-notarize"; }
commit_in() { git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -q "${@:2}"; }
calls() { grep "^$2" "$1/../calls"; }
expect_no_build() {
    if [ "$RC" -ne 0 ]; then pass "refused (exit $RC)"; else fail "exit 0"; fi
    if calls "$1" "swift build" >/dev/null; then fail "swift build ran"; else pass "nothing was built"; fi
}
signed() { tail -n 1 "$1" 2>/dev/null | grep -qxF "$FAKE_SIGNED_MARK"; }
bundle_list() { unzip -Z1 "$1" 2>/dev/null | sort | tr '\n' ' '; }

SIGN_ENV=("DEVELOPER_ID=$FAKE_IDENTITY" NOTARY_PROFILE=test-profile REQUIRE_CODESIGN=1)

# ----------------------------------------------------------- refused early
test_case "DEVELOPER_ID unset, signing required"
R=$(make_repo no-id)
build "$R" REQUIRE_CODESIGN=1 NOTARY_PROFILE=test-profile --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -q DEVELOPER_ID; then pass "names DEVELOPER_ID"; else fail "no DEVELOPER_ID message: $OUT"; fi

test_case "NOTARY_PROFILE unset, full mode"
R=$(make_repo no-profile)
build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 --
expect_no_build "$R"

test_case "versions disagree"
for mode in full sign-only unsigned; do
    R=$(make_repo "mismatch-$mode")
    sed -i '' "s/\"version\": \"$X\"/\"version\": \"0.0.9\"/" "$R/che-telegram-bot-mcp/mcpb/manifest.json"
    git -C "$R" -c user.name=t -c user.email=t@example.invalid commit -qam "bump one manifest"
    case "$mode" in
        full)      build "$R" "${SIGN_ENV[@]}" -- ;;
        sign-only) build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only ;;
        unsigned)  build "$R" -- ;;
    esac
    expect_no_build "$R"
    if printf '%s' "$OUT" | grep -q 'che-telegram-bot-mcp/mcpb/manifest.json: version is 0.0.9'; then pass "$mode: names the manifest"; else fail "$mode: no manifest message: $OUT"; fi
done

test_case "the plugin still pins the previous version: the build goes ahead (#50)"
# The plugin is bumped to X and pinned after the build, from its .sha256 files.
R=$(make_repo plugin-behind)
for w in che-telegram-all-mcp che-telegram-bot-mcp; do
    perl -pi -e 's/^DESIRED_VERSION=.*/DESIRED_VERSION="0.0.9"/; s/^SHA256_PIN_VERSION=.*/SHA256_PIN_VERSION="0.0.9"/' "$R/plugins/che-telegram-mcp/bin/$w-wrapper.sh"
done
git -C "$R" -c user.name=t -c user.email=t@example.invalid commit -qam "the plugin still pins 0.0.9"
build "$R" --
if [ "$RC" -eq 0 ] && [ -d "$R/.build/dist/v$X-unsigned" ]; then pass "built"; else fail "exit $RC: $(printf '%s' "$OUT" | grep -E '✗|Error' | head -3)"; fi
if printf '%s' "$OUT" | grep -q 'plugin is not checked'; then pass "says the plugin is not checked"; else fail "no such line"; fi

test_case "tag v$X already on origin, full mode"
R=$(make_repo tagged)
git -C "$R/../origin.git" tag "v$X" HEAD
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"

test_case "mcpb missing"
R=$(make_repo no-mcpb); rm "$R/../fakebin/mcpb"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -q mcpb; then pass "names mcpb"; else fail "no mcpb message: $OUT"; fi

# --------------------------------------------------------------- full mode
# spectra-scenario: telegram-all-cli / The files of a release / every file of the release
test_case "full mode"
R=$(make_repo full)
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -5)"; fi
DIST="$R/.build/dist/v$X"
for p in CheTelegramAllMCP telegram-all CheTelegramBotMCP CheSlackMCP slack-all CheLineMCP; do
    builds=$(calls "$R" "swift build" | grep -v -- --show-bin-path | grep -- "--product $p")
    for a in arm64 x86_64; do
        if printf '%s\n' "$builds" | grep -q -- "--arch $a"; then pass "$p built for $a"; else fail "$p not built for $a"; fi
    done
    if printf '%s\n' "$builds" | tail -1 | grep -qv -- "--arch"; then pass "$p built for the host last (.build/release usable)"; else fail "$p: last build has an --arch: $(printf '%s\n' "$builds" | tail -1)"; fi
    archs=$(lipo -archs "$DIST/$p" 2>/dev/null | tr ' ' '\n' | sort | tr '\n' ' ')
    if [ "$archs" = "arm64 x86_64 " ]; then pass "$p is universal"; else fail "$p architectures: '$archs'"; fi
    if signed "$DIST/$p"; then pass "dist/$p is the signed file"; else fail "dist/$p is not the signed file"; fi
done
n=$(calls "$R" "xcrun notarytool submit" | wc -l | tr -d ' ')
if [ "$n" -eq 6 ]; then pass "one notarization submission per binary"; else fail "$n notarization submissions"; fi
FILES=$(cd "$DIST" 2>/dev/null && for f in *; do echo "$f"; done | sort | tr '\n' ' ')
WANT="CheLineMCP CheLineMCP.sha256 CheSlackMCP CheSlackMCP.sha256 CheTelegramAllMCP CheTelegramAllMCP.sha256 CheTelegramBotMCP CheTelegramBotMCP.sha256 che-telegram-all-mcp.mcpb che-telegram-all-mcp.mcpb.sha256 che-telegram-bot-mcp.mcpb che-telegram-bot-mcp.mcpb.sha256 slack-all slack-all.sha256 telegram-all telegram-all.sha256 "
if [ "$FILES" = "$WANT" ]; then pass "dist holds exactly the 16 release files"; else fail "dist holds: $FILES"; fi
for f in CheTelegramAllMCP telegram-all CheTelegramBotMCP CheSlackMCP slack-all CheLineMCP che-telegram-all-mcp.mcpb che-telegram-bot-mcp.mcpb; do
    if [ "$(cat "$DIST/$f.sha256" 2>/dev/null)" = "$(shasum -a 256 "$DIST/$f" 2>/dev/null | awk '{print $1}')" ]; then pass "$f.sha256 is its hash"; else fail "$f.sha256 does not match"; fi
done
for pkg in che-telegram-all-mcp:CheTelegramAllMCP che-telegram-bot-mcp:CheTelegramBotMCP; do
    name=${pkg%%:*}; bin=${pkg#*:}
    listed=$(bundle_list "$DIST/$name.mcpb")
    if [ "$listed" = "PRIVACY.md manifest.json server/ server/$bin " ] || [ "$listed" = "PRIVACY.md manifest.json server/$bin " ]; then pass "$name.mcpb holds the manifest, PRIVACY.md and the binary only"; else fail "$name.mcpb holds: $listed"; fi
    if unzip -p "$DIST/$name.mcpb" "server/$bin" 2>/dev/null | cmp -s - "$DIST/$bin"; then pass "$name.mcpb holds the same signed binary as dist"; else fail "$name.mcpb holds a different binary"; fi
done
n=$(calls "$R" "mcpb validate" | wc -l | tr -d ' ')
if [ "$n" -eq 2 ]; then pass "both Telegram manifests validated before packing"; else fail "$n mcpb validate calls"; fi
builds=$(calls "$R" "swift build" | grep -c .); unpinned=$(calls "$R" "swift build" | grep -v -- --force-resolved-versions)
if [ "$builds" -ge 6 ] && [ -z "$unpinned" ]; then pass "every swift build ($builds) uses the versions in Package.resolved (#92)"; else fail "$builds swift builds; without --force-resolved-versions: ${unpinned:-none}"; fi
if ! git -C "$R" status --porcelain -- che-telegram-all-mcp/mcpb che-telegram-bot-mcp/mcpb | grep -qv stale.mcpb; then pass "tracked mcpb directories untouched"; else fail "mcpb directories changed: $(git -C "$R" status --porcelain)"; fi
if printf '%s' "$OUT" | grep -qF "$(git -C "$R" rev-parse HEAD)"; then pass "prints the commit it was built from"; else fail "commit not printed"; fi
if ! ls -d "$R"/.build/release-stage* >/dev/null 2>&1; then pass "staging directory removed"; else fail "staging left: $(ls -d "$R"/.build/release-stage*)"; fi
# spectra-scenario: release-status / The release build finishes / the last line of each build mode
case "$(printf '%s\n' "$OUT" | tail -1)" in *"v$X is not released yet"*"make release-status"*) pass "the last line says v$X is not released yet (#135)" ;; *) fail "last line: $(printf '%s\n' "$OUT" | tail -1)" ;; esac

test_case "a telegram-all binary that reports another version"
R=$(make_repo wrong wrong-version)
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -ne 0 ]; then pass "refused (exit $RC)"; else fail "exit 0"; fi
if printf '%s' "$OUT" | grep -q '0.0.1'; then pass "shows the reported version"; else fail "no version message: $(printf '%s' "$OUT" | tail -3)"; fi
if calls "$R" "codesign --force" >/dev/null; then fail "something was signed first"; else pass "refused before signing"; fi
if [ -e "$R/.build/dist/v$X" ]; then fail "left a dist directory"; else pass "nothing in dist"; fi

test_case "a telegram-all binary that never answers --version"
R=$(make_repo hang hang-version)
start=$(date +%s); build "$R" "${SIGN_ENV[@]}" --; took=$(( $(date +%s) - start ))
if [ "$RC" -ne 0 ] && [ "$took" -lt 60 ]; then pass "refused after ${took}s"; else fail "exit $RC after ${took}s"; fi
if calls "$R" "codesign --force" >/dev/null; then fail "something was signed first"; else pass "refused before signing"; fi

test_case "a telegram-all binary that prints the version and then fails (#94 verify)"
R=$(make_repo fails-after fails-after-version)
build "$R" --
if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q 'exits with 3'; then pass "refused, naming the exit status"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi

test_case "a failing git ls-tree stops the build (#94 verify)"
REAL_GIT=$(command -v git)
for listed in che-telegram-bot-mcp che-telegram-bot-mcp/mcpb; do
    R=$(make_repo "lstree-${listed//\//-}")
    # The listing starts, then git fails: a cut-short list must not read as complete.
    cat > "$R/../fakebin/git" <<EOF
#!/bin/bash
case " \$* " in *" ls-tree "*" -- $listed ") "$REAL_GIT" "\$@" | head -c 40; exit 128 ;; esac
exec "$REAL_GIT" "\$@"
EOF
    chmod +x "$R/../fakebin/git"
    tmp_before=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
    build "$R" --
    tmp_after=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
    if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "cannot list $listed"; then pass "$listed: refused"; else fail "$listed: exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
    if [ "$tmp_after" = "$tmp_before" ]; then pass "$listed: no temporary file left"; else fail "$listed: TMPDIR entries $tmp_before -> $tmp_after"; fi
    if ls "$R/.build/dist" 2>/dev/null | grep -q .; then fail "$listed: wrote dist: $(ls "$R/.build/dist")"; else pass "$listed: nothing in dist"; fi
done

test_case "a telegram-all binary that reports another version, sign-only and unsigned (#94)"
for mode in sign-only unsigned; do
    R=$(make_repo "wrong-$mode" wrong-version)
    if [ "$mode" = sign-only ]; then build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; else build "$R" --; fi
    if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q '0.0.1'; then pass "$mode: refused, showing the reported version"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
    if calls "$R" "codesign --force" >/dev/null; then fail "$mode: something was signed first"; else pass "$mode: refused before signing"; fi
    if [ -e "$R/.build/dist/v$X-$mode" ]; then fail "$mode: left a dist directory"; else pass "$mode: nothing in dist"; fi
done

test_case "a telegram-all binary that reports another version once signed (#94)"
for mode in full sign-only; do
    R=$(make_repo "signed-wrong-$mode" signed-wrong-version)
    if [ "$mode" = full ]; then build "$R" "${SIGN_ENV[@]}" --; DIST="$R/.build/dist/v$X"; else build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; DIST="$R/.build/dist/v$X-sign-only"; fi
    if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q 'signed CheTelegramAllMCP reports "che-telegram-all-mcp 0.0.1"'; then pass "$mode: refused, naming the signed binary"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
    if calls "$R" "codesign --force" >/dev/null; then pass "$mode: the check ran after signing"; else fail "$mode: nothing was signed"; fi
    if [ -e "$DIST" ]; then fail "$mode: left ${DIST#"$R/"}"; else pass "$mode: nothing in dist"; fi
done

test_case "a telegram-all command-line tool that does not start (#62)"
for run in cli-fails:full cli-fails:sign-only cli-other:unsigned cli-signed-fails:full cli-signed-fails:sign-only; do
    variant=${run%%:*}; mode=${run#*:}
    R=$(make_repo "$variant-$mode" "$variant")
    case "$mode" in
        full)      build "$R" "${SIGN_ENV[@]}" --; DIST="$R/.build/dist/v$X" ;;
        sign-only) build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; DIST="$R/.build/dist/v$X-sign-only" ;;
        unsigned)  build "$R" --; DIST="$R/.build/dist/v$X-unsigned" ;;
    esac
    case "$variant" in cli-signed-fails) named="the signed telegram-all does not start" ;; *) named="Error: telegram-all does not start" ;; esac
    if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "$named"; then pass "$variant, $mode: refused, naming it"; else fail "$variant, $mode: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
    signs=$(calls "$R" "codesign --force" | grep -c '/telegram-all$')
    case "$variant" in
        cli-signed-fails) if [ "$signs" -eq 1 ]; then pass "$variant, $mode: the check ran after signing"; else fail "$variant, $mode: signed $signs times"; fi ;;
        *) if calls "$R" "codesign --force" >/dev/null; then fail "$variant, $mode: something was signed first"; else pass "$variant, $mode: refused before signing"; fi ;;
    esac
    if [ -e "$DIST" ]; then fail "$variant, $mode: left ${DIST#"$R/"}"; else pass "$variant, $mode: nothing in dist"; fi
done

test_case "a per-arch build with the wrong architecture"
R=$(make_repo same-arch same-arch)
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q 'x86_64'; then pass "refused, naming x86_64"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi

# ------------------------------------------ back-deployment libraries (#91)
test_case "a binary that needs a library without a system library path (#91)"
SPAN=@rpath/libswiftCompatibilitySpan.dylib
for prog in AllNeedsSpan AllReexportsSpan; do
    if [ "$("$PROGS/$prog-arm64" --version 2>&1)" = "che-telegram-all-mcp $X" ]; then pass "fixture: $prog starts here"; else fail "fixture: $prog does not start: $("$PROGS/$prog-arm64" --version 2>&1 | head -2)"; fi
done
if otool -l "$PROGS/AllReexportsSpan-arm64" | grep -q 'cmd LC_REEXPORT_DYLIB'; then pass "fixture: AllReexportsSpan re-exports it"; else fail "fixture: no LC_REEXPORT_DYLIB in AllReexportsSpan"; fi
for run in all-needs-span:full all-needs-span:sign-only all-needs-span:unsigned bot-needs-span:full line-needs-span:full slack-all-needs-span:full bot-x86-needs-span:full \
           all-reexports-span:full bot-needs-others:full; do
    variant=${run%%:*}; mode=${run#*:}
    # named: "<library>|<load command>|<architectures>", one per library
    case "$variant" in
        all-needs-span)     bin=CheTelegramAllMCP; named=("$SPAN|LC_LOAD_DYLIB|arm64 x86_64"); clean="" ;;
        bot-needs-span)     bin=CheTelegramBotMCP; named=("$SPAN|LC_LOAD_DYLIB|arm64 x86_64"); clean="" ;;
        slack-all-needs-span) bin=slack-all; named=("$SPAN|LC_LOAD_DYLIB|arm64 x86_64"); clean="" ;;
        line-needs-span)    bin=CheLineMCP; named=("$SPAN|LC_LOAD_DYLIB|arm64 x86_64"); clean="" ;;
        bot-x86-needs-span) bin=CheTelegramBotMCP; named=("$SPAN|LC_LOAD_DYLIB|x86_64"); clean=arm64 ;;
        all-reexports-span) bin=CheTelegramAllMCP; named=("$SPAN|LC_REEXPORT_DYLIB|arm64 x86_64"); clean="" ;;
        bot-needs-others)   bin=CheTelegramBotMCP; clean=""
                            named=("@rpath/libswiftCompatibility56.dylib|LC_LOAD_DYLIB|arm64 x86_64"
                                   "$OTHER_LIB|LC_LOAD_DYLIB|arm64 x86_64"
                                   "@loader_path/libnext.dylib|LC_LOAD_DYLIB|arm64 x86_64"
                                   "/usr/lib/swift/libswiftCompatibilitySpan.dylib|LC_LOAD_DYLIB|arm64 x86_64"
                                   "/usr/lib/../../tmp/libclimb.dylib|LC_LOAD_DYLIB|arm64 x86_64") ;;
    esac
    R=$(make_repo "$variant-$mode" "$variant")
    case "$mode" in
        full)      build "$R" "${SIGN_ENV[@]}" --; DIST="$R/.build/dist/v$X" ;;
        sign-only) build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; DIST="$R/.build/dist/v$X-sign-only" ;;
        unsigned)  build "$R" --; DIST="$R/.build/dist/v$X-unsigned" ;;
    esac
    if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "$bin loads a library without a system library path"; then pass "$variant, $mode: refused, naming $bin"; else fail "$variant, $mode: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
    for entry in "${named[@]}"; do
        lib=${entry%%|*}; rest=${entry#*|}; cmd=${rest%%|*}
        for a in ${rest#*|}; do
            if printf '%s' "$OUT" | grep -qF "$lib ($cmd, $a)"; then pass "$variant, $mode: names $lib ($cmd, $a)"; else fail "$variant, $mode: does not name $lib ($cmd, $a)"; fi
        done
    done
    for a in $clean; do
        if printf '%s' "$OUT" | grep -qF "$SPAN (LC_LOAD_DYLIB, $a)"; then fail "$variant, $mode: names $a, which does not load it"; else pass "$variant, $mode: does not name $a"; fi
    done
    # Every binary is checked before any is signed, so a refusal of a later
    # one comes before telegram-all is signed or notarized as well.
    if calls "$R" "codesign --force" >/dev/null; then fail "$variant, $mode: something was signed"; else pass "$variant, $mode: nothing was signed"; fi
    if calls "$R" "xcrun notarytool submit" >/dev/null; then fail "$variant, $mode: something was sent to Apple"; else pass "$variant, $mode: nothing was sent to Apple"; fi
    if [ -e "$DIST" ]; then fail "$variant, $mode: left ${DIST#"$R/"}"; else pass "$variant, $mode: nothing in dist"; fi
done

test_case "binaries that load it weakly are released (#91)"
R=$(make_repo weak-span weak-span)
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -eq 0 ] && [ -f "$R/.build/dist/v$X/CheTelegramBotMCP" ]; then pass "exit 0, written to .build/dist/v$X"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
if otool -l "$R/.build/dist/v$X/CheTelegramAllMCP" 2>/dev/null | grep -q 'cmd LC_LOAD_WEAK_DYLIB'; then pass "fixture: the released telegram-all loads it weakly"; else fail "fixture: no weak load in the released telegram-all"; fi

test_case "an otool that fails, or lists no load commands, stops the build (#91)"
REAL_OTOOL=$(command -v otool)
for how in fails no-listing; do
    R=$(make_repo "otool-$how")
    case "$how" in
        # The whole listing, then a failure: it must not read as a clean listing.
        fails)      printf '#!/bin/bash\n"%s" "$@"\nexit 1\n' "$REAL_OTOOL" > "$R/../fakebin/otool"
                    want="otool cannot list the load commands of CheTelegramAllMCP" ;;
        # What otool prints, with exit 0, for a file that is not Mach-O.
        no-listing) printf '#!/bin/bash\nfor last; do :; done\necho "$last: is not an object file"\n' > "$R/../fakebin/otool"
                    want="otool lists load commands for 0 of the 2 architectures in CheTelegramAllMCP" ;;
    esac
    chmod +x "$R/../fakebin/otool"
    build "$R" "${SIGN_ENV[@]}" --
    if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "$want"; then pass "$how: refused ($want)"; else fail "$how: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
    if calls "$R" "codesign --force" >/dev/null; then fail "$how: something was signed first"; else pass "$how: refused before signing"; fi
    if [ -e "$R/.build/dist/v$X" ]; then fail "$how: left a dist directory"; else pass "$how: nothing in dist"; fi
done

# ---------------------------------------------------------- other modes
test_case "--sign-only without NOTARY_PROFILE"
R=$(make_repo sign-only); git -C "$R" tag "v$X"
build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only
if [ "$RC" -eq 0 ]; then pass "exit 0 even though tag v$X exists"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -5)"; fi
if calls "$R" "xcrun notarytool" >/dev/null; then fail "notarytool ran"; else pass "notarytool never ran"; fi
if [ -f "$R/.build/dist/v$X-sign-only/CheTelegramBotMCP" ] && [ ! -e "$R/.build/dist/v$X" ]; then pass "written to .build/dist/v$X-sign-only"; else fail "dist: $(ls "$R/.build/dist" 2>&1)"; fi
n=$(calls "$R" "codesign --force" | wc -l | tr -d ' ')
if [ "$n" -eq 6 ]; then pass "every binary signed"; else fail "$n codesign calls"; fi
if signed "$R/.build/dist/v$X-sign-only/CheTelegramAllMCP"; then pass "dist holds the signed file"; else fail "dist holds an unsigned file"; fi
# spectra-scenario: release-status / The release build finishes / the last line of each build mode
case "$OUT" in *"not released yet"*) fail "a build that is never released speaks of a release" ;; *"Do not release these files."*) pass "says only that these files are not for release" ;; *) fail "last line: $(printf '%s\n' "$OUT" | tail -1)" ;; esac

test_case "--sign-only without DEVELOPER_ID"
R=$(make_repo sign-only-no-id)
build "$R" REQUIRE_CODESIGN=1 -- --sign-only
expect_no_build "$R"

test_case "no DEVELOPER_ID, signing not required"
R=$(make_repo unsigned)
build "$R" --
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -5)"; fi
if calls "$R" "codesign" >/dev/null; then fail "codesign ran"; else pass "nothing signed"; fi
if [ -f "$R/.build/dist/v$X-unsigned/CheTelegramAllMCP.sha256" ] && [ ! -e "$R/.build/dist/v$X" ]; then pass "written to .build/dist/v$X-unsigned"; else fail "dist: $(ls "$R/.build/dist" 2>&1)"; fi
if printf '%s' "$OUT" | grep -qi 'not signed'; then pass "warns that it is not signed"; else fail "no warning"; fi

# ------------------------------------------------------- tied to a commit
test_case "an uncommitted change to a tracked file"
R=$(make_repo dirty); echo "local edit" >> "$R/plugins/che-telegram-mcp/README.md"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -qi 'uncommitted'; then pass "says the tree has uncommitted changes"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi
build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only
if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -qi 'uncommitted'; then pass "--sign-only builds it with a warning"; else fail "--sign-only: exit $RC"; fi

test_case "a Package.resolved on disk but not tracked (#92)"
for mode in full sign-only; do
    R=$(make_repo "untracked-resolved-$mode")
    git -C "$R" rm -q --cached che-telegram-bot-mcp/Package.resolved && git -C "$R" -c user.name=t -c user.email=t@example.invalid commit -q -m "stop tracking the lock file"
    if [ -f "$R/che-telegram-bot-mcp/Package.resolved" ]; then pass "$mode: the file is still on disk"; else fail "$mode: setup removed the file"; fi
    if [ "$mode" = full ]; then build "$R" "${SIGN_ENV[@]}" --; else build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; fi
    expect_no_build "$R"
    if printf '%s' "$OUT" | grep -q 'che-telegram-bot-mcp/Package.resolved is not tracked'; then pass "$mode: says it is not tracked"; else fail "$mode: no message: $(printf '%s' "$OUT" | tail -3)"; fi
done

test_case "a tracked Package.resolved missing from the working tree (#92)"
R=$(make_repo missing-resolved); rm "$R/che-telegram-bot-mcp/Package.resolved"
build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only
expect_no_build "$R"
if printf '%s' "$OUT" | grep -q 'che-telegram-bot-mcp/Package.resolved is missing'; then pass "--sign-only: says it is missing"; else fail "--sign-only: no message: $(printf '%s' "$OUT" | tail -3)"; fi

test_case "an untracked file in a package's Sources"
R=$(make_repo untracked); echo "// local" > "$R/che-telegram-all-mcp/Sources/Extra.swift"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"

test_case "an untracked or ignored Package@swift-*.swift (#94)"
R=$(make_repo untracked-manifest)
echo "// swift-tools-version: 6.0" > "$R/che-telegram-bot-mcp/Package@swift-6.swift"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -qF 'che-telegram-bot-mcp/Package@swift-6.swift'; then pass "names the untracked manifest"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi
rm "$R/che-telegram-bot-mcp/Package@swift-6.swift"
printf 'Package@swift-*.swift\n' > "$R/che-telegram-bot-mcp/.gitignore"
git -C "$R" add che-telegram-bot-mcp/.gitignore && commit_in "$R" -m "ignore version-specific manifests"
echo "// swift-tools-version: 6.4" > "$R/che-telegram-bot-mcp/Package@swift-6.4.swift"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -qF 'che-telegram-bot-mcp/Package@swift-6.4.swift'; then pass "names the ignored manifest"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi

test_case "an ignored file in a package's Sources (#94)"
R=$(make_repo ignored-source)
printf 'Generated.swift\n.DS_Store\n' > "$R/che-telegram-all-mcp/Sources/.gitignore"
git -C "$R" add che-telegram-all-mcp/Sources/.gitignore && commit_in "$R" -m "ignore generated files"
echo "// generated" > "$R/che-telegram-all-mcp/Sources/Generated.swift"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -qF 'che-telegram-all-mcp/Sources/Generated.swift'; then pass "names the ignored file"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi
rm "$R/che-telegram-all-mcp/Sources/Generated.swift"; : > "$R/che-telegram-all-mcp/Sources/.DS_Store"
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -eq 0 ]; then pass "an ignored .DS_Store does not stop the release"; else fail "refused for .DS_Store: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi

test_case "an untracked .DS_Store, also under a non-ASCII folder (#94 verify)"
R=$(make_repo untracked-ds-store)
mkdir -p "$R/che-telegram-all-mcp/Sources/Ünicode"
: > "$R/che-telegram-all-mcp/Sources/.DS_Store"; : > "$R/che-telegram-all-mcp/Sources/Ünicode/.DS_Store"
if [ -n "$(git -C "$R" ls-files --others --exclude-standard -- che-telegram-all-mcp/Sources)" ]; then pass "the .DS_Store files are untracked, not ignored"; else fail "fixture: the .DS_Store files are ignored"; fi
tmp_before=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
build "$R" "${SIGN_ENV[@]}" --
tmp_after=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
if [ "$RC" -eq 0 ]; then pass "a .DS_Store Finder made does not stop the release"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
if [ "$tmp_after" = "$tmp_before" ]; then pass "a successful build leaves no temporary file"; else fail "TMPDIR entries $tmp_before -> $tmp_after"; fi
R=$(make_repo untracked-unicode)
mkdir -p "$R/che-telegram-all-mcp/Sources/Ünicode"; echo "// extra" > "$R/che-telegram-all-mcp/Sources/Ünicode/Extra.swift"
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF 'che-telegram-all-mcp/Sources/Ünicode/Extra.swift'; then pass "an untracked source under a non-ASCII folder is named as it is"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi

test_case "a symlink in a package's mcpb directory"
R=$(make_repo symlink); echo "outside" > "$SCRATCH/symlink/outside.txt"
ln -s ../../../outside.txt "$R/che-telegram-all-mcp/mcpb/EXTRA.md"
git -C "$R" add che-telegram-all-mcp/mcpb/EXTRA.md && git -C "$R" -c user.name=t -c user.email=t@example.invalid commit -qm "add a symlink"
build "$R" "${SIGN_ENV[@]}" --
expect_no_build "$R"
if printf '%s' "$OUT" | grep -q 'symlink'; then pass "names the symlink"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi

test_case "a symlink tracked anywhere in a package, in every mode (#94)"
echo "outside" > "$SCRATCH/outside.swift"
for link in che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Linked.swift che-telegram-bot-mcp/Package.swift che-telegram-bot-mcp/mcpb/EXTRA.md; do
    for mode in full sign-only unsigned; do
        R=$(make_repo "symlink-${link//\//-}-$mode")
        # Replace the file if there is one (Package.swift), and make sure the
        # link is really what the commit tracks.
        rm -f "$R/$link" && ln -s "$SCRATCH/outside.swift" "$R/$link" &&
            git -C "$R" add "$link" && commit_in "$R" -m "add a symlink" &&
            [ "$(git -C "$R" ls-tree HEAD -- "$link" | cut -c1-6)" = 120000 ] || { fail "$mode, $link: fixture not committed"; continue; }
        tmp_before=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
        case "$mode" in
            full)      build "$R" "${SIGN_ENV[@]}" -- ;;
            sign-only) build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only ;;
            unsigned)  build "$R" -- ;;
        esac
        tmp_after=$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')
        [ "$tmp_after" = "$tmp_before" ] || fail "$mode, $link: TMPDIR entries $tmp_before -> $tmp_after"
        if [ "$RC" -ne 0 ] && ! calls "$R" "swift build" >/dev/null; then pass "$mode, $link: refused before any build"; else fail "$mode, $link: exit $RC"; fi
        if printf '%s' "$OUT" | grep -q symlink && printf '%s' "$OUT" | grep -qF "$link"; then pass "$mode, $link: names it"; else fail "$mode, $link: no message: $(printf '%s' "$OUT" | tail -2)"; fi
    done
done

# --------------------------------------------- bundles hold the commit (#94)
test_case "a non-ASCII file name under mcpb (#94)"
R=$(make_repo non-ascii); git -C "$R" config core.quotePath true   # git's default, whatever the global config says
printf 'notes\n' > "$R/che-telegram-all-mcp/mcpb/說明.md"
git -C "$R" add "che-telegram-all-mcp/mcpb/說明.md" && commit_in "$R" -m "a non-ASCII name"
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
if [ "$(unzip -p "$R/.build/dist/v$X/che-telegram-all-mcp.mcpb" '說明.md' 2>/dev/null)" = notes ]; then pass "packed under its real name"; else fail "not packed as 說明.md: $(unzip -Z1 "$R/.build/dist/v$X/che-telegram-all-mcp.mcpb" 2>&1 | tr '\n' ' ')"; fi

test_case "a dirty tree's sign-only and unsigned bundles hold the commit's files (#94)"
for mode in sign-only unsigned; do
    R=$(make_repo "dirty-pack-$mode")
    committed=$(cat "$R/che-telegram-bot-mcp/mcpb/PRIVACY.md")
    echo "an uncommitted line" >> "$R/che-telegram-bot-mcp/mcpb/PRIVACY.md"
    if [ "$mode" = sign-only ]; then build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; else build "$R" --; fi
    if [ "$RC" -eq 0 ]; then pass "$mode: exit 0"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
    if [ "$(unzip -p "$R/.build/dist/v$X-$mode/che-telegram-bot-mcp.mcpb" PRIVACY.md 2>/dev/null)" = "$committed" ]; then pass "$mode: the bundle holds the committed PRIVACY.md"; else fail "$mode: the bundle does not hold the committed PRIVACY.md"; fi
    if printf '%s' "$OUT" | grep -q 'committed manifest'; then pass "$mode: the warning says the bundles hold the committed manifest"; else fail "$mode: no such warning: $(printf '%s' "$OUT" | grep -i uncommitted)"; fi
done

test_case "a commit made while a sign-only build runs does not reach its bundles (#94)"
R=$(make_repo moved-sign-only); START=$(git -C "$R" rev-parse HEAD)
committed=$(cat "$R/che-telegram-bot-mcp/mcpb/PRIVACY.md")
during_build "$R" "echo 'a later line' >> '$R/che-telegram-bot-mcp/mcpb/PRIVACY.md' && git -C '$R' -c user.name=t -c user.email=t@example.invalid commit -qam later"
build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only
if [ "$RC" -eq 0 ] && [ "$(git -C "$R" rev-parse HEAD)" != "$START" ]; then pass "built while HEAD moved (exit 0)"; else fail "exit $RC, or HEAD did not move: $(printf '%s' "$OUT" | tail -3)"; fi
if [ "$(unzip -p "$R/.build/dist/v$X-sign-only/che-telegram-bot-mcp.mcpb" PRIVACY.md 2>/dev/null)" = "$committed" ]; then pass "the bundle holds the PRIVACY.md of the commit it printed"; else fail "the bundle holds the later commit's PRIVACY.md"; fi

test_case "the checkout changes while a full build runs (#94)"
# While the bot package builds (the edit reaches its binary) and during the
# first notarization wait (it reaches nothing, but the tree is no longer the
# commit's).
for when in build notarization; do
for change in commit edit untracked; do
    R=$(make_repo "moved-full-$when-$change")
    mkdir -p "$R/.build/dist/v$X"; echo old > "$R/.build/dist/v$X/old-asset"
    case "$change" in
        commit)    cmd="echo 'a later line' >> '$R/che-telegram-bot-mcp/mcpb/PRIVACY.md' && git -C '$R' -c user.name=t -c user.email=t@example.invalid commit -qam later"
                   want="HEAD is now" ;;
        edit)      cmd="echo 'local edit' >> '$R/plugins/che-telegram-mcp/README.md'"
                   want="plugins/che-telegram-mcp/README.md" ;;
        untracked) cmd="echo '// local' > '$R/che-telegram-bot-mcp/Sources/Extra.swift'"
                   want="che-telegram-bot-mcp/Sources/Extra.swift" ;;
    esac
    "during_$when" "$R" "$cmd"
    build "$R" "${SIGN_ENV[@]}" --
    if [ "$RC" -ne 0 ]; then pass "$when, $change: refused (exit $RC)"; else fail "$when, $change: exit 0"; fi
    if [ -e "$R/../hook" ] || [ -e "$R/../hook-notarize" ]; then fail "$when, $change: the change was never made"; else pass "$when, $change: the change was made"; fi
    # Every binary was notarized, so the refusal is the check at the end.
    n=$(calls "$R" "xcrun notarytool submit" | wc -l | tr -d ' ')
    if [ "$n" -eq 6 ]; then pass "$when, $change: refused after every notarization"; else fail "$when, $change: $n notarization submissions: $(printf '%s' "$OUT" | tail -3)"; fi
    if printf '%s' "$OUT" | grep -q 'changed while' && printf '%s' "$OUT" | grep -qF "$want"; then pass "$when, $change: says what changed ($want)"; else fail "$when, $change: no message: $(printf '%s' "$OUT" | tail -4)"; fi
    if [ -e "$R/.build/dist/v$X" ]; then fail "$when, $change: left .build/dist/v$X: $(ls "$R/.build/dist/v$X" | tr '\n' ' ')"; else pass "$when, $change: no .build/dist/v$X"; fi
    if ! ls -d "$R"/.build/release-stage* >/dev/null 2>&1; then pass "$when, $change: staging directory removed"; else fail "$when, $change: staging left"; fi
done
done

# version_cases <short name of the variants> <binary> <what it prints before the version>
version_cases() {
    local short=$1 bin=$2 before=$3 mode R DIST start took
    test_case "a $bin that reports another version, in every mode (#114, #207, #112)"
    for mode in full sign-only unsigned; do
        R=$(make_repo "$short-wrong-$mode" "$short-wrong-version")
        case "$mode" in
            full)      build "$R" "${SIGN_ENV[@]}" --; DIST="$R/.build/dist/v$X" ;;
            sign-only) build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; DIST="$R/.build/dist/v$X-sign-only" ;;
            unsigned)  build "$R" --; DIST="$R/.build/dist/v$X-unsigned" ;;
        esac
        if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "$bin reports \"${before}0.0.1\"" && printf '%s' "$OUT" | grep -qF "expected \"$before$X\""; then pass "$mode: refused, naming both versions"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
        if calls "$R" "codesign --force" | grep -q "/$bin\$"; then fail "$mode: $bin was signed first"; else pass "$mode: refused before $bin was signed"; fi
        if [ -e "$DIST" ]; then fail "$mode: left ${DIST#"$R/"}"; else pass "$mode: nothing in dist"; fi
    done

    test_case "a $bin that never answers --version (#114, #207, #112)"
    R=$(make_repo "$short-hang" "$short-hang-version")
    start=$(date +%s); build "$R" "${SIGN_ENV[@]}" --; took=$(( $(date +%s) - start ))
    if [ "$RC" -ne 0 ] && [ "$took" -lt 60 ] && printf '%s' "$OUT" | grep -q "$bin reports"; then pass "refused after ${took}s"; else fail "exit $RC after ${took}s: $(printf '%s' "$OUT" | tail -2)"; fi
    if calls "$R" "codesign --force" | grep -q "/$bin\$"; then fail "$bin was signed first"; else pass "refused before $bin was signed"; fi

    test_case "a $bin that reports another version once signed (#114, #207, #112)"
    for mode in full sign-only; do
        R=$(make_repo "$short-signed-wrong-$mode" "$short-signed-wrong-version")
        if [ "$mode" = full ]; then build "$R" "${SIGN_ENV[@]}" --; DIST="$R/.build/dist/v$X"; else build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; DIST="$R/.build/dist/v$X-sign-only"; fi
        if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "signed $bin reports \"${before}0.0.1\""; then pass "$mode: refused, naming the signed binary"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
        if calls "$R" "codesign --force" | grep -q "/$bin\$"; then pass "$mode: the check ran after signing"; else fail "$mode: $bin was not signed"; fi
        if [ -e "$DIST" ]; then fail "$mode: left ${DIST#"$R/"}"; else pass "$mode: nothing in dist"; fi
    done
}

# --------------------------- che-slack-mcp (#114) and che-line-mcp (#207)
# short name of the variants | package | server | the type that has its version
for server in "slack|che-slack-mcp|CheSlackMCP|CheSlackMCPServer" "line|che-line-mcp|CheLineMCP|LineServer"; do
    IFS='|' read -r short pkg bin type <<< "$server"
    test_case "a package without an mcpb directory gets no bundle, in every mode: $pkg (#114, #207)"
    for mode in full sign-only unsigned; do
        R=$(make_repo "$short-no-bundle-$mode")
        if [ "$mode" = full ]; then
            if git -C "$R" ls-tree -r --name-only HEAD -- "$pkg" | grep -q "^$pkg/mcpb/"; then fail "full: fixture tracks $pkg/mcpb"; fi
            build "$R" "${SIGN_ENV[@]}" --; DIST="$R/.build/dist/v$X"
        else
            # Left in the working tree, not committed: the bundles hold the commit's files.
            mkdir -p "$R/$pkg/mcpb"; echo '{}' > "$R/$pkg/mcpb/manifest.json"
            if [ "$mode" = sign-only ]; then build "$R" "DEVELOPER_ID=$FAKE_IDENTITY" REQUIRE_CODESIGN=1 -- --sign-only; else build "$R" --; fi
            DIST="$R/.build/dist/v$X-$mode"
        fi
        if [ "$RC" -eq 0 ]; then pass "$mode: exit 0"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
        if [ -f "$DIST/$bin" ] && [ -f "$DIST/$bin.sha256" ]; then pass "$mode: $bin and its .sha256 in dist"; else fail "$mode: dist: $(ls "$DIST" 2>&1 | tr '\n' ' ')"; fi
        if ls "$DIST" 2>/dev/null | grep -q "^$pkg\.mcpb"; then fail "$mode: a $pkg bundle was written"; else pass "$mode: no $pkg bundle"; fi
        if printf '%s' "$OUT" | grep -q "no $pkg/mcpb"; then pass "$mode: says $pkg gets no bundle"; else fail "$mode: no message: $(printf '%s' "$OUT" | grep -i "$short" | tail -3)"; fi
    done

    version_cases "$short" "$bin" "$pkg "

    test_case "a server version of $pkg that disagrees stops the build (#114, #207)"
    R=$(make_repo "$short-mismatch")
    sed -i '' "s/static let version = \"$X\"/static let version = \"0.0.9\"/" "$R/$pkg/Sources/${bin}Core/Server.swift"
    commit_in "$R" -am "leave the server behind"
    build "$R" "${SIGN_ENV[@]}" --
    expect_no_build "$R"
    if printf '%s' "$OUT" | grep -qF "$pkg/Sources/${bin}Core/Server.swift: $type.version is 0.0.9"; then pass "names the server"; else fail "no message: $(printf '%s' "$OUT" | grep '✗')"; fi

    test_case "a wrapper of $pkg that still pins the previous version does not stop the build (#107, #207)"
    R=$(make_repo "$short-previous-pin")
    sed -i '' "s/^DESIRED_VERSION=\"$X\"$/DESIRED_VERSION=\"0.0.9\"/" "$R/plugins/$pkg/bin/$pkg-wrapper.sh"
    commit_in "$R" -am "the wrapper still pins the previous version"
    build "$R" "${SIGN_ENV[@]}" --
    if [ "$RC" -eq 0 ] && [ -f "$R/.build/dist/v$X/$bin.sha256" ]; then pass "built, with the sha256 to pin"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi

    test_case "${pkg}'s Package.resolved, Sources and symlinks are checked (#114, #207)"
    R=$(make_repo "$short-untracked-resolved")
    git -C "$R" rm -q --cached "$pkg/Package.resolved" && commit_in "$R" -m "stop tracking the lock file"
    build "$R" "${SIGN_ENV[@]}" --
    expect_no_build "$R"
    if printf '%s' "$OUT" | grep -q "$pkg/Package.resolved is not tracked"; then pass "an untracked Package.resolved is named"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi
    R=$(make_repo "$short-untracked-source"); echo "// local" > "$R/$pkg/Sources/Extra.swift"
    build "$R" "${SIGN_ENV[@]}" --
    expect_no_build "$R"
    if printf '%s' "$OUT" | grep -qF "$pkg/Sources/Extra.swift"; then pass "an untracked source is named"; else fail "no message: $(printf '%s' "$OUT" | tail -3)"; fi
    for mode in full unsigned; do
        R=$(make_repo "$short-symlink-$mode"); link="$pkg/Sources/${bin}Core/Linked.swift"
        ln -s "$SCRATCH/outside.swift" "$R/$link" && git -C "$R" add "$link" && commit_in "$R" -m "add a symlink" || { fail "$mode: fixture not committed"; continue; }
        if [ "$mode" = full ]; then build "$R" "${SIGN_ENV[@]}" --; else build "$R" --; fi
        if [ "$RC" -ne 0 ] && ! calls "$R" "swift build" >/dev/null && printf '%s' "$OUT" | grep -qF "$link"; then pass "$mode: a symlink is refused before any build, naming it"; else fail "$mode: exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
    done
done

# ------------------------------------------------------------ slack-all (#112)
version_cases slack-all slack-all ""

test_case "a slack-all whose --version line is not the version alone (#112)"
R=$(make_repo slack-all-line slack-all-other-line)
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qF "slack-all reports \"slack-all $X\""; then pass "refused, quoting the line"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -2)"; fi
if calls "$R" "codesign --force" >/dev/null; then fail "something was signed"; else pass "refused before anything was signed"; fi

# ----------------------------------------------------------- dist handling
test_case "the second notarization fails"
R=$(FAKE_MODE=notarize-fails-second make_repo second-fails)
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -ne 0 ]; then pass "refused (exit $RC)"; else fail "exit 0"; fi
if [ -e "$R/.build/dist/v$X" ]; then fail "left $(ls "$R/.build/dist/v$X" | wc -l | tr -d ' ') files in .build/dist/v$X"; else pass "no .build/dist/v$X left"; fi

test_case "a stale file in .build/dist/vX"
R=$(make_repo stale); mkdir -p "$R/.build/dist/v$X"; echo old > "$R/.build/dist/v$X/old-asset"
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -eq 0 ] && [ ! -e "$R/.build/dist/v$X/old-asset" ]; then pass "gone after a successful run"; else fail "exit $RC; still there: $(ls "$R/.build/dist/v$X" 2>&1 | tr '\n' ' ')"; fi

test_case "the fixed staging directory of older builds is removed"
R=$(make_repo old-stage); mkdir -p "$R/.build/release-stage/dist"; echo old > "$R/.build/release-stage/dist/CheTelegramAllMCP"
build "$R" "${SIGN_ENV[@]}" --
if [ "$RC" -eq 0 ] && [ ! -e "$R/.build/release-stage" ]; then pass "removed"; else fail "exit $RC; .build/release-stage still there"; fi

# ------------------------------------------------------------------- make
test_case "make targets with DEVELOPER_ID unset"
R=$(make_repo make)
for target in release-signed sign-check; do
    run_make "$R" -- "$target"
    if [ "$RC" -ne 0 ]; then pass "make $target refused (exit $RC)"; else fail "make $target: exit 0"; fi
done
if calls "$R" "swift build" >/dev/null; then fail "swift build ran"; else pass "nothing was built"; fi

test_case "make sign-check with DEVELOPER_ID set"
R=$(make_repo make-sign-check)
run_make "$R" "DEVELOPER_ID=$FAKE_IDENTITY" NOTARY_PROFILE=test-profile VERSION_CHECK_TIMEOUT=$TEST_VERSION_TIMEOUT -- sign-check
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
if calls "$R" "xcrun notarytool submit" >/dev/null; then fail "sign-check notarized"; else pass "nothing was notarized"; fi
if [ -d "$R/.build/dist/v$X-sign-only" ] && [ ! -e "$R/.build/dist/v$X" ]; then pass "a sign-only build"; else fail "dist: $(ls "$R/.build/dist" 2>&1)"; fi

test_case "make release-signed with both variables set"
R=$(make_repo make-release)
run_make "$R" "DEVELOPER_ID=$FAKE_IDENTITY" NOTARY_PROFILE=test-profile VERSION_CHECK_TIMEOUT=$TEST_VERSION_TIMEOUT -- release-signed
if [ "$RC" -eq 0 ]; then pass "exit 0"; else fail "exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
n=$(calls "$R" "xcrun notarytool submit" | wc -l | tr -d ' ')
if [ "$n" -eq 6 ] && [ -d "$R/.build/dist/v$X" ]; then pass "notarized every binary and wrote .build/dist/v$X"; else fail "$n submissions; dist: $(ls "$R/.build/dist" 2>&1)"; fi
run_make "$R" -- check-sha256
# The wrappers hold HEAD's pins, which are not this fake build's.
if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -qE 'SHA256_PIN (is not set|does not match)'; then pass "check-sha256 refuses pins that are not the build's"; else fail "check-sha256 before the pins: exit $RC: $(printf '%s' "$OUT" | tail -3)"; fi
for pair in che-telegram-mcp/bin/che-telegram-all-mcp:CheTelegramAllMCP che-telegram-mcp/bin/che-telegram-bot-mcp:CheTelegramBotMCP che-slack-mcp/bin/che-slack-mcp:CheSlackMCP che-line-mcp/bin/che-line-mcp:CheLineMCP; do
    perl -pi -e "s/^SHA256_PIN_VERSION=.*/SHA256_PIN_VERSION=\"$X\"/; s/^SHA256_PIN=.*/SHA256_PIN=\"$(cat "$R/.build/dist/v$X/${pair#*:}.sha256")\"/" \
        "$R/plugins/${pair%%:*}-wrapper.sh"
done
run_make "$R" -- check-sha256
if [ "$RC" -eq 0 ]; then pass "check-sha256 passes with the pins set from .build/dist/v$X"; else fail "check-sha256 with the pins: exit $RC: $(printf '%s' "$OUT" | grep '✗')"; fi

test_case "plain make and make check-pins"
R=$(make_repo make-default); git -C "$R" tag "v$X"
run_make "$R" --
if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'release-signed'; then pass "plain make lists the targets"; else fail "plain make: exit $RC: $OUT"; fi
if [ -s "$R/../calls" ]; then fail "plain make ran tools: $(head -2 "$R/../calls")"; else pass "plain make runs nothing"; fi
run_make "$R" -- check-pins
if [ "$RC" -eq 0 ]; then pass "check-pins passes on a released version"; else fail "check-pins: exit $RC"; fi
run_make "$R" -- check-build-versions
if [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q "tag v$X already exists"; then pass "check-build-versions refuses the released version"; else fail "check-build-versions: exit $RC"; fi
run_make "$R" -- check-versions
if [ "$RC" -ne 0 ]; then pass "check-versions refuses the released version"; else fail "check-versions: exit 0"; fi

echo ""
echo "Ran $TOTAL test cases, $FAIL failure(s)."
[ "$FAIL" -eq 0 ]
