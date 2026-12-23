#!/bin/bash
# Behaviour of plugins/che-slack-mcp/bin/che-slack-mcp-wrapper.sh
# (PsychQuant/che-msg#99, task 6.1 of add-che-slack-mcp; #107).
#
# Runs the wrapper against a private HOME with an empty environment (env -i,
# tests/lib/slack_wrapper_harness.sh). The HOME holds, as each case needs, a
# fake CheSlackMCP that records its environment, arguments and first stdin
# line; a fake `security` that records every call and fails; and a fake `curl`
# that records every call and either fails or serves a fake asset. Nothing
# reaches the network, the real Keychain or the real ~/bin.
#
# Design (獨立的 che-slack-mcp plugin): the wrapper pins DESIRED_VERSION,
# downloads the binary from that release only, and reads and exports no
# credential — CheSlackMCP reads each workspace's session from the Keychain
# itself. What a download may install is tested in test-wrapper-checksum.sh;
# slow, killed, concurrent and failing downloads, and the install lock and
# temporary files of wrappers before #107, in test-wrapper-download.sh.
#
# Tests:
#   1. An installed binary at the pinned version starts with the client's
#      stdin; the wrapper writes nothing to stdout and calls neither curl nor
#      security.
#   2. The binary's environment holds no Slack credential: no variable named
#      SLACK_* other than the two pacing overrides, none whose name contains
#      TOKEN or COOKIE, and no value shaped like a Slack token (xox?-…).
#   3. The pacing overrides SLACK_MCP_MIN_INTERVAL_MS and
#      SLACK_MCP_MAX_CONCURRENCY reach the binary unchanged, and so do its
#      arguments.
#   4. No binary and the download fails: exit 1, nothing started, and stdout
#      answers the initialize request (numeric id) with a JSON-RPC error whose
#      data.docsUrl is the README section "When slack does not start". Only the
#      pinned release's asset was asked for; stderr says how to install or
#      build it by hand.
#   5. The same with a string request id.
#   6. No binary and the download works: the asset named exactly CheSlackMCP
#      of the pinned release is installed in ~/bin with the version record,
#      and started with the client's stdin.
#   7. A ~/bin binary whose record names an older version is started and
#      upgraded in the background, and the next start runs the new one; when
#      the download fails, the installed binary and its record stay.
#   8. A source build under ~/Developer/che-msg/che-slack-mcp is used as it
#      is: no download, nothing written to ~/bin.
#   9. A first request other than initialize gets "method not found".
#  10. A plugin without lib/download.sh or lib/startup-error.sh says that it
#      is incomplete and starts nothing.
#  11. No case reached curl except the download cases, and no case called
#      security.
#
# Usage:
#   bash tests/che-slack-mcp/test-wrapper.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/slack_wrapper_harness.sh"
slack_scratch slack-wrapper

ASSET="$SCRATCH/asset"; slack_binary "$ASSET" "the release asset"
COPY=$(slack_copy "$SCRATCH/plugin" "$SLACK_DESIRED" "$(sha "$ASSET")")   # pins the fake asset
INSTALLED="$SCRATCH/installed-binary"; slack_binary "$INSTALLED"          # what slack_home installs

# ----------------------------------------------------------------------
test_case "An installed binary at the pinned version starts with the client's stdin"
H="$SCRATCH/installed"; slack_home "$H"
initialize 1 > "$H/in"
slack_run "$H" "$SLACK_WRAPPER" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H"
check_no_network "$H"
if [ ! -e "$H/security.calls" ]; then pass "security never called"; else fail "security was called: $(cat "$H/security.calls")"; fi

# ----------------------------------------------------------------------
test_case "The binary's environment holds no Slack credential"
# Reads the env -0 dump of case 1 (empty environment) and of case 3 (pacing
# overrides set), one NUL-separated record per variable.
check_env() {
    local label=$1 dump=$2
    if [ ! -s "$dump" ]; then fail "$label: no environment recorded"; return; fi
    local problems
    problems=$(python3 - "$dump" <<'EOF'
import re, sys
allowed = {"SLACK_MCP_MIN_INTERVAL_MS", "SLACK_MCP_MAX_CONCURRENCY"}
for record in open(sys.argv[1], "rb").read().split(b"\0"):
    if not record:
        continue
    name, _, value = record.decode("utf-8", "replace").partition("=")
    if name.upper().startswith("SLACK_") and name not in allowed:
        print(f"variable {name} is set")
    if re.search(r"TOKEN|COOKIE", name, re.I):
        print(f"variable {name} looks like a credential")
    if re.search(r"xox[a-z]-", value):
        print(f"variable {name} holds a value shaped like a Slack token")
EOF
)
    if [ $? -ne 0 ]; then fail "$label: the check could not run"; return; fi
    if [ -z "$problems" ]; then pass "$label: no Slack credential in the binary's environment"; else fail "$label: $problems"; fi
}
check_env "empty environment" "$SCRATCH/installed/binary.env"

# ----------------------------------------------------------------------
test_case "The pacing overrides and the arguments reach the binary unchanged"
H="$SCRATCH/pacing"; slack_home "$H"
initialize 2 > "$H/in"
slack_run "$H" "$SLACK_WRAPPER" "" SLACK_MCP_MIN_INTERVAL_MS=500 SLACK_MCP_MAX_CONCURRENCY=2; RC=$?
check_status 0 "$RC" "$H"
if tr '\0' '\n' < "$H/binary.env" | grep -qx 'SLACK_MCP_MIN_INTERVAL_MS=500' \
   && tr '\0' '\n' < "$H/binary.env" | grep -qx 'SLACK_MCP_MAX_CONCURRENCY=2'; then
    pass "both overrides reached the binary"
else
    fail "an override did not reach the binary"
fi
check_env "pacing overrides set" "$H/binary.env"
if [ ! -e "$H/security.calls" ]; then pass "security never called"; else fail "security was called"; fi
env -i HOME="$H" PATH="$H/fakebin:/usr/bin:/bin" /bin/bash "$SLACK_WRAPPER" --one "two words" < "$H/in" > "$H/out" 2> "$H/err"
if [ "$(cat "$H/binary.args")" = "--one
two words" ]; then pass "the arguments reached the binary"; else fail "arguments: $(tr '\n' '|' < "$H/binary.args")"; fi

# ----------------------------------------------------------------------
test_case "No binary and a failed download answer the initialize request (numeric id)"
H="$SCRATCH/nobinary"; slack_home "$H" none
initialize 9 > "$H/in"
slack_run "$H" "$SLACK_WRAPPER" "" "$LONG_WAIT"; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 9
check_reason "$H" "could not be installed"
check_pinned_only "$H"
check_nothing_installed "$H"
check_clean "$H"
if grep -qF "$SLACK_ASSET_URL -o ~/bin/CheSlackMCP.new" "$H/err" && grep -q 'swift build -c release' "$H/err"; then
    pass "stderr says how to install it by hand and how to build it"
else
    fail "stderr: $(head -c 600 "$H/err")"
fi

# ----------------------------------------------------------------------
test_case "No binary and a failed download answer the initialize request (string id)"
H="$SCRATCH/nobinary-string"; slack_home "$H" none
initialize '"abc"' > "$H/in"
slack_run "$H" "$SLACK_WRAPPER" "" "$LONG_WAIT"; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" '"abc"'

# ----------------------------------------------------------------------
test_case "No binary and a working download install the pinned release's CheSlackMCP"
H="$SCRATCH/download"; slack_home "$H" none; slack_serve "$H" "$ASSET"
initialize 3 > "$H/in"
slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$ASSET")"
check_pinned_only "$H"
check_installed "$H" "$ASSET"
check_clean "$H"

# ----------------------------------------------------------------------
test_case "An older installed version is upgraded, and kept when the download fails"
H="$SCRATCH/upgrade"; slack_home "$H" installed 0.0.1; slack_serve "$H" "$ASSET"
initialize 4 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
if wait_no_fetch "$H"; then pass "the download ended"; else fail "the download is still running"; fi
check_pinned_only "$H"
check_installed "$H" "$ASSET"
echo " (the next start)"
rm -f "$H/started"
slack_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$ASSET")"
echo " (the download fails)"
H="$SCRATCH/upgrade-fails"; slack_home "$H" installed 0.0.1
initialize 5 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
if grep -q 'running the installed binary' "$H/err"; then pass "stderr says the installed binary is run"; else fail "stderr: $(head -c 300 "$H/err")"; fi
if wait_no_fetch "$H"; then pass "the download ended"; else fail "the download is still running"; fi
if cmp -s "$H/bin/CheSlackMCP" "$INSTALLED"; then pass "the installed binary is kept"; else fail "the binary was replaced"; fi
if [ "$(record_of "$H")" = 0.0.1 ]; then pass "version record unchanged after the failed download"; else fail "version record changed"; fi
check_clean "$H"

# ----------------------------------------------------------------------
test_case "A source build is used as it is"
H="$SCRATCH/source"; slack_home "$H" none; slack_serve "$H" "$ASSET"
slack_binary "$H/Developer/che-msg/che-slack-mcp/.build/release/CheSlackMCP" "a source build"
initialize 6 > "$H/in"
slack_run "$H" "$SLACK_WRAPPER" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/Developer/che-msg/che-slack-mcp/.build/release/CheSlackMCP")"
check_no_network "$H"
if [ -z "$(ls -A "$H/bin")" ]; then pass "nothing written to ~/bin"; else fail "~/bin was written: $(ls -A "$H/bin")"; fi

# ----------------------------------------------------------------------
# spectra-scenario: slack-plugin-install / The first request is not initialize / server/discover first
test_case "A first request other than initialize gets method not found"
H="$SCRATCH/discover"; slack_home "$H" none
NOPIN=$(slack_copy "$SCRATCH/plugin-nopin" "" "")
echo '{"jsonrpc":"2.0","id":8,"method":"server/discover"}' > "$H/in"
slack_run "$H" "$NOPIN" ""; RC=$?
check_status 1 "$RC" "$H"
if [ "$(grep -c . "$H/out")" = 1 ] && jq -e '.id == 8 and .error.code == -32601' "$H/out" >/dev/null 2>&1; then
    pass "stdout holds one -32601 answer for id 8"
else
    fail "stdout: $(head -c 300 "$H/out")"
fi
check_no_network "$H"

# ----------------------------------------------------------------------
# spectra-scenario: slack-plugin-install / The plugin is incomplete / lib/download.sh is missing
test_case "An incomplete plugin says so and starts nothing"
for missing in download.sh startup-error.sh; do
    echo " (without lib/$missing)"
    H="$SCRATCH/incomplete-$missing"; slack_home "$H"
    BROKEN=$(slack_copy "$SCRATCH/plugin-without-$missing")
    rm -f "$SCRATCH/plugin-without-$missing/lib/$missing"
    initialize 7 > "$H/in"
    slack_run "$H" "$BROKEN" ""; RC=$?
    check_status 1 "$RC" "$H"
    # Without startup-error.sh nothing reads the request, so the id is null.
    if [ "$missing" = download.sh ]; then check_error "$H" 7; else check_error "$H" null; fi
    check_reason "$H" "incomplete"
    check_no_network "$H"
done
echo " (a wrapper that does not name its plugin to lib/download.sh)"
H="$SCRATCH/unnamed"; slack_home "$H"
BROKEN=$(slack_copy "$SCRATCH/plugin-unnamed")
perl -pi -e 's/^DOWNLOAD_PLUGIN=.*//' "$BROKEN"
initialize 17 > "$H/in"
slack_run "$H" "$BROKEN" "" DOWNLOAD_PLUGIN=../elsewhere; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 17

# ----------------------------------------------------------------------
test_case "Only the download cases reached curl, and nothing called security"
others=""
for f in "$SCRATCH"/*/curl.calls; do
    [ -e "$f" ] || continue
    case "$(basename "$(dirname "$f")")" in
        nobinary|nobinary-string|download|upgrade|upgrade-fails) ;;
        *) others="$others $f" ;;
    esac
done
if [ -z "$others" ]; then pass "curl called only by the download cases"; else fail "curl was called:$others"; fi
calls=$(ls "$SCRATCH"/*/security.calls 2>/dev/null || true)
if [ -z "$calls" ]; then pass "security never called in any case"; else fail "security called: $calls"; fi

finish_tests
