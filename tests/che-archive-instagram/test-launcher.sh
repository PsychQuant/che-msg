#!/bin/bash
# Tests plugins/che-archive-instagram/scripts/instagram-archive.sh (#129) with a stand-in for swift: which
# Swift it accepts, where it builds, and that it passes the arguments on. Nothing is compiled, and no
# browser is started.
#
# Usage:
#   bash tests/che-archive-instagram/test-launcher.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DIR="$(cd "$SCRIPT_DIR/../../plugins/che-archive-instagram" && pwd -P)"
LAUNCHER="$PLUGIN_DIR/scripts/instagram-archive.sh"
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/instagram-launcher-XXXXXX") || exit 1
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || exit 1
trap 'rm -rf "$SCRATCH"' EXIT

FAILURES=0
check() {  # $1 = name, $2... = command that has to succeed
    local name="$1"; shift
    if "$@"; then echo "PASS $name"; else
        echo "FAIL $name (exit $RC)"; printf '%s\n' "$OUT" | sed 's/^/    /'; FAILURES=$((FAILURES + 1))
    fi
}
says() { printf '%s\n' "$OUT" | grep -qF -- "$1"; }
exit_is() { [ "$RC" -eq "$1" ]; }

# Only these tools are on PATH, so that the Swift of this Mac is not found.
mkdir -p "$SCRATCH/bin"
for tool in bash cat chmod cksum cut dirname mkdir sed uname; do
    ln -s "$(command -v "$tool")" "$SCRATCH/bin/$tool"
done

fake_swift() {  # $1 = version line, $2 = exit code of --version, $3 = exit code of build
    cat > "$SCRATCH/bin/swift" <<SWIFT
#!/bin/bash
if [ "\$1" = --version ]; then echo "$1"; exit $2; fi
printf '%s\n' "\$@" > "$SCRATCH/build-arguments"
echo "compiler output"
[ $3 -eq 0 ] || exit $3
while [ \$# -gt 0 ]; do [ "\$1" = --scratch-path ] && out="\$2"; shift; done
mkdir -p "\$out/release"
printf '%s\n' '#!/bin/bash' 'printf "argument:%s\n" "\$@"' 'echo "script:\$INSTAGRAM_ARCHIVE_PAGE_SCRIPT"' 'exit 3' > "\$out/release/instagram-archive"
chmod +x "\$out/release/instagram-archive"
SWIFT
    chmod +x "$SCRATCH/bin/swift"
}
run() {
    rm -f "$SCRATCH/build-arguments"
    STDOUT=$(env -i HOME="$SCRATCH/home" PATH="$SCRATCH/bin" /bin/bash "$LAUNCHER" "$@" 2>"$SCRATCH/stderr"); RC=$?
    OUT="$STDOUT"$'\n'"$(cat "$SCRATCH/stderr")"
}

echo "test-launcher.sh (#129)"

# spectra-scenario: instagram-archive / The launcher runs / Swift on this Mac
run help
check "no swift: exit 1" exit_is 1
check "no swift: says what is missing" says "找不到 swift"
check "no swift: says what to install" says "xcode-select --install"

fake_swift "xcode-select: error" 1 0; run help
check "swift that fails to run: exit 1" exit_is 1
check "swift that fails to run: says what to install" says "xcode-select --install"
check "swift that fails to run: nothing is built" test ! -e "$SCRATCH/build-arguments"

fake_swift "Apple Swift version 5.10 (swiftlang-5.10.0.13)" 0 0; run help
check "Swift 5.10: exit 1" exit_is 1
check "Swift 5.10: names the version it needs" says "需要 Swift 6"
check "Swift 5.10: nothing is built" test ! -e "$SCRATCH/build-arguments"

fake_swift "Apple Swift version 6.1 (swiftlang-6.1.0.110)" 0 1; run help
check "failing build: exit 1" exit_is 1
check "failing build: says so" says "建置失敗"
check "failing build: shows the compiler's output" says "compiler output"

fake_swift "swift-driver version: 1.120 Apple Swift version 6.1 (swiftlang-6.1.0.110)" 0 0
run archive --profile 'My Profile' --output "/tmp/a 'b' \$c"
check "Swift 6.1: the tool's exit code is passed on" exit_is 3
check "arguments are passed on unchanged" test "$STDOUT" = "argument:archive
argument:--profile
argument:My Profile
argument:--output
argument:/tmp/a 'b' \$c
script:$PLUGIN_DIR/scripts/instagram-page.js"
BUILD=$(sed -n '/^--scratch-path$/{n;p;}' "$SCRATCH/build-arguments")
builds_outside() { case "$BUILD" in "$SCRATCH/home/Library/Caches/che-archive-instagram/"?*) true ;; *) false ;; esac; }
check "the build goes to the user's caches, not into the plugin" builds_outside
check "the script it hands over exists" test -f "$PLUGIN_DIR/scripts/instagram-page.js"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES check(s) failed"; exit 1; fi
echo "all checks passed"
