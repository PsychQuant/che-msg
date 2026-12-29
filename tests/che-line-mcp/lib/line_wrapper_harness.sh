#!/bin/bash
# Runs copies of the che-line-mcp wrapper against a private HOME with an empty
# environment (env -i) (PsychQuant/che-msg#207). Sourced by the wrapper tests
# in tests/che-line-mcp/. Modelled on tests/lib/slack_wrapper_harness.sh.
#
# The HOME holds, as each case needs, a fake CheLineMCP; a fake `sw_vers` that
# reports the macOS version in <home>/macos (26.0 without it); fakes of `security`,
# `open` and `osascript` that record every call and fail; and the scriptable
# fake curl (tests/lib/fake_curl.sh), which fails unless the test gives it an
# asset to serve. Nothing reaches the network, the Keychain, LINE or the real
# ~/bin.
#
# Only copies are run: the wrapper in the repository would find the build of
# the checkout it lies in, and once its pin is set it could download. A copy
# looks in <plugin copy>/usr-local-bin instead of /usr/local/bin.
#
# wait_until, wait_no_fetch, hold_lock, install_fake_curl and serve_asset come
# from the che-telegram-mcp tests' harness; the wrappers it names are not run.

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../lib/wrapper_harness.sh"

# WRAPPER_UNDER_TEST runs the tests against another copy.
LINE_WRAPPER="${WRAPPER_UNDER_TEST:-$HARNESS_ROOT/plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh}"
[ -f "$LINE_WRAPPER" ] || { echo "FAIL wrapper not found: $LINE_WRAPPER" >&2; exit 1; }
LINE_DESIRED=$(sed -n 's/^DESIRED_VERSION="\([0-9]*\.[0-9]*\.[0-9]*\)"$/\1/p' "$LINE_WRAPPER")
[ -n "$LINE_DESIRED" ] || { echo "FAIL the wrapper has no DESIRED_VERSION=\"x.y.z\" line" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required for these tests. Install via 'brew install jq'." >&2; exit 1; }
LINE_DOCS_URL="https://github.com/PsychQuant/che-msg/blob/main/plugins/che-line-mcp/README.md#line-%E6%B2%92%E6%9C%89%E5%95%9F%E5%8B%95%E6%99%82"
LINE_ASSET_URL="https://github.com/PsychQuant/che-msg/releases/download/v$LINE_DESIRED/CheLineMCP"
# Long enough for a fake download on a loaded machine; one that fails ends the
# wait at once.
LONG_WAIT=CHE_LINE_MCP_INSTALL_WAIT=30

FAIL=0
TOTAL=0
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }
test_case() { TOTAL=$((TOTAL + 1)); echo "Test: $1"; }
# finish_tests: the last line of a test file; its status is the file's.
finish_tests() {
    local f
    for f in "$SCRATCH"/*/forbidden.calls; do
        [ -e "$f" ] && fail "a case called security, open or osascript: $(head -c 300 "$f")"
    done
    echo ""; echo "Ran $TOTAL test cases, $FAIL failure(s)."; [ "$FAIL" -eq 0 ]
}

# line_scratch <name>: sets SCRATCH, removed on exit together with every
# process started in it.
line_scratch() {
    SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/$1-XXXXXX") && [ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] ||
        { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
    trap 'pkill -KILL -f -- "$SCRATCH" 2>/dev/null; rm -rf "${SCRATCH:?}"' EXIT
}

# line_binary <path> [text] [version line]: a CheLineMCP stand-in. For --version
# it prints the version line (without one: the pinned version's; "hang": it
# prints nothing and stays). Started otherwise, it records its arguments, its
# own sha256 and the first stdin line, and exits 0. <text> goes into a comment,
# so that two stand-ins differ.
line_binary() {
    local answer="echo '${3-che-line-mcp $LINE_DESIRED}'"
    [ "${3-}" = hang ] && answer="exec sleep 60"
    mkdir -p "$(dirname "$1")"
    printf '#!/bin/bash\nif [ "${1:-}" = --version ]; then cat > "$HOME/probe.stdin"; %s; exit 0; fi\n' "$answer" > "$1"
    cat >> "$1" <<'EOS'
printf '%s\n' "$@" > "$HOME/binary.args"
shasum -a 256 < "$0" | cut -d' ' -f1 >> "$HOME/started"
if IFS= read -r -t 2 line; then printf '%s\n' "$line" > "$HOME/stdin.txt"; fi
exit 0
EOS
    echo "# ${2:-installed}" >> "$1"
    chmod +x "$1"
}
sha() { shasum -a 256 < "$1" 2>/dev/null | cut -d' ' -f1; }

# line_home <home> [installed|none] [recorded version]
line_home() {
    local tool
    mkdir -p "$1/bin" "$1/fakebin"
    if [ "${2:-installed}" = installed ]; then
        line_binary "$1/bin/CheLineMCP"
        echo "${3:-$LINE_DESIRED}" > "$1/bin/.CheLineMCP.version"
    fi
    for tool in security open osascript; do
        printf '#!/bin/bash\necho "%s $*" >> "$HOME/forbidden.calls"\nexit 44\n' "$tool" > "$1/fakebin/$tool"
        chmod +x "$1/fakebin/$tool"
    done
    printf '#!/bin/bash\n[ "$*" = -productVersion ] || exit 1\ncat "$HOME/macos" 2>/dev/null || echo 26.0\n' > "$1/fakebin/sw_vers"
    chmod +x "$1/fakebin/sw_vers"
    install_fake_curl "$1"
}

# line_copy <dir> [<pin version> <pin>]: a copy of the wrapper and its lib/,
# with the pins set (without them: no pin); prints the copy's path. The real
# wrapper pins the real release's sha256, which a fake asset never matches.
line_copy() {
    local copy="$1/bin/$(basename "$LINE_WRAPPER")" lib
    lib="$(dirname "$LINE_WRAPPER")/../lib"
    mkdir -p "$1/bin"
    [ -d "$lib" ] && cp -R "$lib" "$1/lib"
    cp "$LINE_WRAPPER" "$copy"
    perl -pi -e "s/^SHA256_PIN_VERSION=\".*\"\$/SHA256_PIN_VERSION=\"${2:-}\"/; s/^SHA256_PIN=\".*\"\$/SHA256_PIN=\"${3:-}\"/" "$copy"
    grep -qx "SHA256_PIN_VERSION=\"${2:-}\"" "$copy" && grep -qx "SHA256_PIN=\"${3:-}\"" "$copy" ||
        echo "line_copy: the wrapper has no SHA256_PIN_VERSION / SHA256_PIN line to set" >&2
    PLACE="$1/usr-local-bin/" perl -pi -e 's{"/usr/local/bin/(?=\$BINARY_NAME")}{"$ENV{PLACE}}' "$copy"
    grep -qF "\"$1/usr-local-bin/\$BINARY_NAME\"" "$copy" || echo "line_copy: the wrapper does not look in /usr/local/bin" >&2
    echo "$copy"
}

# initialize <id as jq literal>
initialize() { printf '{"jsonrpc":"2.0","id":%s,"method":"initialize","params":{}}\n' "$1"; }

# line_run <home> <wrapper> <tag> [VAR=value ...]: one start, reading
# <home>/in; stdout to <home>/out<tag>, stderr to <home>/err<tag>; returns its
# exit status. line_spawn: the same in the background; $! is its PID.
line_run() {
    local home=$1 wrapper=$2 tag=$3; shift 3
    env -i HOME="$home" PATH="$home/fakebin:/usr/bin:/bin" "$@" \
        /bin/bash "$wrapper" < "$home/in" > "$home/out$tag" 2> "$home/err$tag"
}
line_spawn() {
    local home=$1 wrapper=$2 tag=$3; shift 3
    env -i HOME="$home" PATH="$home/fakebin:/usr/bin:/bin" "$@" \
        /bin/bash "$wrapper" < "$home/in" > "$home/out$tag" 2> "$home/err$tag" &
}

line_stage() { echo "$1/bin/.che-line-mcp-download"; }
record_of() { cat "$1/bin/.CheLineMCP.version" 2>/dev/null; }
reason() { head -1 "$1/out" | jq -r '.error.message' 2>/dev/null; }
now() { perl -MTime::HiRes=time -e 'printf "%.1f", time'; }
since() { perl -e 'printf "%.1f", $ARGV[1] - $ARGV[0]' "$1" "$(now)"; }
within() { perl -e 'exit !($ARGV[0] <= $ARGV[1])' "$1" "$2"; }
# urls <home>: every URL the fake curl was asked for.
urls() { grep -o 'https\{0,1\}://[^ ]*' "$1/curl.calls" 2>/dev/null; }

check_status() {   # <expected> <actual> <home>
    if [ "$2" = "$1" ]; then pass "exit status $1"; else fail "exit status $2, not $1 (stderr: $(head -c 300 "$3/err"))"; fi
}

# check_started <home> <expected sha256>: that binary was started once, with
# --exports alone, read the client's stdin, and the wrapper wrote nothing to
# stdout.
check_started() {
    if [ "$(cat "$1/started" 2>/dev/null)" = "$2" ]; then pass "the expected binary was started, once"; else fail "started: '$(tr '\n' ' ' 2>/dev/null < "$1/started")', not once $2 (stderr: $(head -c 300 "$1/err"))"; fi
    if [ "$(cat "$1/binary.args" 2>/dev/null)" = --exports ]; then pass "its only argument is --exports"; else fail "arguments: $(cat "$1/binary.args" 2>/dev/null | tr '\n' ' ')"; fi
    if cmp -s "$1/stdin.txt" "$1/in"; then pass "it read the client's stdin"; else fail "it did not receive the client's stdin"; fi
    if [ ! -s "$1/out" ]; then pass "the wrapper wrote nothing to stdout"; else fail "stdout: $(head -c 200 "$1/out")"; fi
}

# check_error <home> <expected id as jq literal>
check_error() {
    if [ "$(grep -c . "$1/out")" = 1 ] && head -1 "$1/out" | jq -e --argjson id "$2" --arg url "$LINE_DOCS_URL" '
        .jsonrpc == "2.0" and .id == $id and .error.code == -32000
        and (.error.message | type == "string" and length > 20)
        and .error.data.docsUrl == $url' >/dev/null 2>&1; then
        pass "stdout answers the initialize request with the error"
    else
        fail "stdout is not the expected JSON-RPC error: $(head -c 300 "$1/out")"
    fi
    if [ ! -e "$1/started" ]; then pass "no binary started"; else fail "a binary was started"; fi
}
check_reason() {   # <home> <substring>
    case "$(reason "$1")" in *"$2"*) pass "the message says \"$2\"" ;; *) fail "the message does not say \"$2\": $(reason "$1")" ;; esac
}
check_stderr() {   # <home> <substring>
    if grep -qF -- "$2" "$1/err"; then pass "stderr says \"$2\""; else fail "stderr does not say \"$2\": $(head -c 300 "$1/err")"; fi
}
check_quiet() {   # <home>
    if [ ! -s "$1/err" ]; then pass "stderr is empty"; else fail "stderr: $(head -c 300 "$1/err")"; fi
}

check_installed() {   # <home> <asset file>
    if cmp -s "$1/bin/CheLineMCP" "$2"; then pass "~/bin/CheLineMCP is the asset"; else fail "~/bin/CheLineMCP is not the asset"; fi
    if [ -x "$1/bin/CheLineMCP" ]; then pass "it is executable"; else fail "it is not executable"; fi
    if [ "$(record_of "$1")" = "$LINE_DESIRED" ]; then pass "version record says $LINE_DESIRED"; else fail "version record: '$(record_of "$1")'"; fi
}
check_nothing_installed() {   # <home>
    if [ ! -e "$1/bin/CheLineMCP" ]; then pass "nothing installed"; else fail "~/bin/CheLineMCP was installed"; fi
    if [ ! -e "$1/bin/.CheLineMCP.version" ]; then pass "no version record"; else fail "a version record was written: $(record_of "$1")"; fi
}
check_kept() {   # <home> <binary file> <record>
    if cmp -s "$1/bin/CheLineMCP" "$2"; then pass "the installed binary is kept"; else fail "the installed binary was replaced"; fi
    if [ "$(record_of "$1")" = "$3" ]; then pass "its record is unchanged"; else fail "record: $(record_of "$1")"; fi
}
# check_clean <home>: ~/bin holds nothing but the binary, its record and the
# staging directory.
check_clean() {
    local left
    left=$(ls -A "$1/bin" | grep -vx -e CheLineMCP -e '\.CheLineMCP\.version' -e '\.che-line-mcp-download' | tr '\n' ' ')
    if [ -z "$left" ]; then pass "no other file in ~/bin"; else fail "left in ~/bin: $left"; fi
}
check_pinned_only() {   # <home>
    if [ -n "$(urls "$1")" ] && ! urls "$1" | grep -qvxF "$LINE_ASSET_URL"; then
        pass "only the pinned release's asset was asked for"
    else
        fail "asked for: $(urls "$1" | sort -u | tr '\n' ' ')"
    fi
}
check_no_network() {   # <home>
    if [ ! -e "$1/curl.calls" ] && [ ! -e "$(line_stage "$1")" ]; then pass "no download attempted"; else fail "a download was started: $(cat "$1/curl.calls" 2>/dev/null)"; fi
}
check_fetch_ended() {   # <home> [seconds]
    if wait_no_fetch "$1" "${2:-15}"; then pass "the download has ended"; else fail "the download is still running"; fi
}
