#!/bin/bash
# Runs the che-slack-mcp wrapper against a private HOME with an empty
# environment (env -i) (PsychQuant/che-msg#99, #107). Sourced by the wrapper
# tests in tests/che-slack-mcp/.
#
# The HOME holds, as each case needs, a fake CheSlackMCP, a fake `security`
# that records every call and fails, and the scriptable fake curl
# (tests/lib/fake_curl.sh), which fails unless the test gives it an asset to
# serve. Nothing reaches the network, the real Keychain or the real ~/bin.
#
# wait_until, wait_no_fetch, install_fake_curl and the serve functions come from the
# che-telegram-mcp tests' harness; the wrappers it names are not run.

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wrapper_harness.sh"

# WRAPPER_UNDER_TEST runs the tests against another copy.
SLACK_WRAPPER="${WRAPPER_UNDER_TEST:-$HARNESS_ROOT/plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh}"
[ -f "$SLACK_WRAPPER" ] || { echo "FAIL wrapper not found: $SLACK_WRAPPER" >&2; exit 1; }
SLACK_DESIRED=$(sed -n 's/^DESIRED_VERSION="\(.*\)"$/\1/p' "$SLACK_WRAPPER")
[ -n "$SLACK_DESIRED" ] || { echo "FAIL the wrapper has no DESIRED_VERSION=\"x.y.z\" line" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required for these tests. Install via 'brew install jq'." >&2; exit 1; }
SLACK_DOCS_URL="https://github.com/PsychQuant/che-msg/blob/main/plugins/che-slack-mcp/README.md#when-slack-does-not-start"
SLACK_ASSET_URL="https://github.com/PsychQuant/che-msg/releases/download/v$SLACK_DESIRED/CheSlackMCP"
# Long enough for a fake download on a loaded machine; one that fails ends the
# wait at once.
LONG_WAIT=CHE_SLACK_MCP_INSTALL_WAIT=30

FAIL=0
TOTAL=0
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }
test_case() { TOTAL=$((TOTAL + 1)); echo "Test: $1"; }
# finish_tests: the last line of a test file; its status is the file's.
finish_tests() { echo ""; echo "Ran $TOTAL test cases, $FAIL failure(s)."; [ "$FAIL" -eq 0 ]; }

# slack_scratch <name>: sets SCRATCH, removed on exit together with every
# process started in it.
slack_scratch() {
    SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/$1-XXXXXX") && [ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] ||
        { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
    trap 'pkill -KILL -f -- "$SCRATCH" 2>/dev/null; chflags -R nouchg "$SCRATCH" 2>/dev/null; rm -rf "$SCRATCH"' EXIT
}

# slack_binary <path> [text]: a CheSlackMCP stand-in. Started, it records its
# environment (env -0, so a value with a newline stays one record), its
# arguments, its own sha256 and the first stdin line, and exits 0. <text> goes
# into a comment, so that two stand-ins differ.
slack_binary() {
    mkdir -p "$(dirname "$1")"
    cat > "$1" <<'EOF'
#!/bin/bash
/usr/bin/env -0 > "$HOME/binary.env"
printf '%s\n' "$@" > "$HOME/binary.args"
shasum -a 256 < "$0" | cut -d' ' -f1 >> "$HOME/started"
if IFS= read -r -t 2 line; then printf '%s\n' "$line" > "$HOME/stdin.txt"; fi
exit 0
EOF
    echo "# ${2:-installed}" >> "$1"
    chmod +x "$1"
}
sha() { shasum -a 256 < "$1" 2>/dev/null | cut -d' ' -f1; }

# slack_home <home> [installed|none] [recorded version]
slack_home() {
    mkdir -p "$1/bin" "$1/fakebin"
    if [ "${2:-installed}" = installed ]; then
        slack_binary "$1/bin/CheSlackMCP"
        echo "${3:-$SLACK_DESIRED}" > "$1/bin/.CheSlackMCP.version"
    fi
    printf '#!/bin/bash\necho "$*" >> "$HOME/security.calls"\nexit 44\n' > "$1/fakebin/security"
    chmod +x "$1/fakebin/security"
    install_fake_curl "$1"
}

# slack_serve <home> <file>: the fake curl serves <file> as the release asset,
# and lists it, with its digest, in the release API. The wrapper asks only for
# the asset; the API is there so that a wrapper that did ask would get as far
# as installing.
slack_serve() {
    serve_asset "$1" "$2"
    serve_release_api "$1" CheSlackMCP "$2" "$SLACK_DESIRED"
}

# slack_copy <dir> [<pin version> <pin>]: a copy of the wrapper and its lib/,
# with the pins set; prints the copy's path. The real wrapper pins the real
# release's sha256, which a fake asset never matches. A wrapper without the
# lines to set is reported on stderr and still copied, so that the case shows
# what it does.
slack_copy() {
    local copy="$1/bin/$(basename "$SLACK_WRAPPER")" lib
    lib="$(dirname "$SLACK_WRAPPER")/../lib"
    mkdir -p "$1/bin"
    [ -d "$lib" ] && cp -R "$lib" "$1/lib"
    cp "$SLACK_WRAPPER" "$copy"
    if [ $# -gt 1 ]; then
        perl -pi -e "s/^SHA256_PIN_VERSION=\".*\"\$/SHA256_PIN_VERSION=\"$2\"/; s/^SHA256_PIN=\".*\"\$/SHA256_PIN=\"$3\"/" "$copy"
        grep -qx "SHA256_PIN_VERSION=\"$2\"" "$copy" && grep -qx "SHA256_PIN=\"$3\"" "$copy" ||
            echo "slack_copy: the wrapper has no SHA256_PIN_VERSION / SHA256_PIN line to set" >&2
    fi
    echo "$copy"
}

# initialize <id as jq literal>
initialize() { printf '{"jsonrpc":"2.0","id":%s,"method":"initialize","params":{}}\n' "$1"; }

# slack_run <home> <wrapper> <tag> [VAR=value ...]: one start, reading
# <home>/in; stdout to <home>/out<tag>, stderr to <home>/err<tag>; returns its
# exit status. slack_spawn: the same in the background; $! is its PID.
slack_run() {
    local home=$1 wrapper=$2 tag=$3; shift 3
    env -i HOME="$home" PATH="$home/fakebin:/usr/bin:/bin" "$@" \
        /bin/bash "$wrapper" < "$home/in" > "$home/out$tag" 2> "$home/err$tag"
}
slack_spawn() {
    local home=$1 wrapper=$2 tag=$3; shift 3
    env -i HOME="$home" PATH="$home/fakebin:/usr/bin:/bin" "$@" \
        /bin/bash "$wrapper" < "$home/in" > "$home/out$tag" 2> "$home/err$tag" &
}

slack_stage() { echo "$1/bin/.che-slack-mcp-download"; }
record_of() { cat "$1/bin/.CheSlackMCP.version" 2>/dev/null; }
reason() { head -1 "$1/out" | jq -r '.error.message' 2>/dev/null; }
now() { perl -MTime::HiRes=time -e 'printf "%.1f", time'; }
since() { perl -e 'printf "%.1f", $ARGV[1] - $ARGV[0]' "$1" "$(now)"; }
within() { perl -e 'exit !($ARGV[0] <= $ARGV[1])' "$1" "$2"; }
# urls <home>: every URL the fake curl was asked for.
urls() { grep -o 'https\{0,1\}://[^ ]*' "$1/curl.calls" 2>/dev/null; }

check_status() {   # <expected> <actual> <home>
    if [ "$2" = "$1" ]; then pass "exit status $1"; else fail "exit status $2, not $1 (stderr: $(head -c 300 "$3/err"))"; fi
}

# check_started <home> [expected sha256]: a binary was started once, read the
# client's stdin, and the wrapper wrote nothing to stdout.
check_started() {
    local starts
    starts=$(grep -c . "$1/started" 2>/dev/null)
    if [ "$starts" = 1 ]; then pass "binary started"; else fail "binary started ${starts:-0} time(s) (stderr: $(head -c 300 "$1/err"))"; fi
    if [ $# -gt 1 ]; then
        if [ "$(cat "$1/started" 2>/dev/null)" = "$2" ]; then pass "it is the expected binary"; else fail "not the expected binary"; fi
    fi
    if cmp -s "$1/stdin.txt" "$1/in"; then pass "binary read the client's stdin"; else fail "binary did not receive the client's stdin"; fi
    if [ ! -s "$1/out" ]; then pass "wrapper wrote nothing to stdout"; else fail "stdout: $(head -c 200 "$1/out")"; fi
}

# check_error <home> <expected id as jq literal>
check_error() {
    if [ "$(grep -c . "$1/out")" = 1 ] && head -1 "$1/out" | jq -e --argjson id "$2" --arg url "$SLACK_DOCS_URL" '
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

check_installed() {   # <home> <asset file>
    if cmp -s "$1/bin/CheSlackMCP" "$2"; then pass "~/bin/CheSlackMCP is the asset"; else fail "~/bin/CheSlackMCP is not the asset"; fi
    if [ -x "$1/bin/CheSlackMCP" ]; then pass "it is executable"; else fail "it is not executable"; fi
    if [ "$(record_of "$1")" = "$SLACK_DESIRED" ]; then pass "version record says $SLACK_DESIRED"; else fail "version record: '$(record_of "$1")'"; fi
}
check_nothing_installed() {   # <home>
    if [ ! -e "$1/bin/CheSlackMCP" ]; then pass "nothing installed"; else fail "~/bin/CheSlackMCP was installed"; fi
    if [ ! -e "$1/bin/.CheSlackMCP.version" ]; then pass "no version record"; else fail "a version record was written: $(record_of "$1")"; fi
}
# check_clean <home>: ~/bin holds nothing but the binary, its record and the
# staging directory.
check_clean() {
    local left
    left=$(ls -A "$1/bin" | grep -vx -e CheSlackMCP -e '\.CheSlackMCP\.version' -e '\.che-slack-mcp-download' | tr '\n' ' ')
    if [ -z "$left" ]; then pass "no temporary file or lock left in ~/bin"; else fail "left in ~/bin: $left"; fi
}
check_pinned_only() {   # <home>
    if [ -n "$(urls "$1")" ] && ! urls "$1" | grep -qvxF "$SLACK_ASSET_URL"; then
        pass "only the pinned release's asset was asked for"
    else
        fail "asked for: $(urls "$1" | sort -u | tr '\n' ' ')"
    fi
}
check_no_network() {   # <home>
    if [ ! -e "$1/curl.calls" ]; then pass "no download attempted"; else fail "curl was called: $(cat "$1/curl.calls")"; fi
}
