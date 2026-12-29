#!/bin/bash
# Which binary the che-line-mcp wrapper starts, and what it answers when there
# is none (PsychQuant/che-msg#207).
#
# Runs copies of the wrapper against private HOMEs and a fake curl
# (tests/che-line-mcp/lib/line_wrapper_harness.sh).
#
# Usage: bash tests/che-line-mcp/test-wrapper.sh
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/line_wrapper_harness.sh"
line_scratch line-wrapper

ASSET="$SCRATCH/asset"; line_binary "$ASSET" "the release asset"
PINNED=$(line_copy "$SCRATCH/plugin" "$LINE_DESIRED" "$(sha "$ASSET")")
NOPIN=$(line_copy "$SCRATCH/plugin-nopin")
PACKAGED=$(line_copy "$SCRATCH/plugin-packaged" "$LINE_DESIRED" "$(sha "$ASSET")")
line_binary "$SCRATCH/plugin-packaged/server/CheLineMCP" "in the plugin"

# spectra-scenario: line-plugin-install / The user names a binary / a packaged binary and an older one in ~/bin
test_case "CHE_LINE_MCP_BINARY wins over every other binary"
H="$SCRATCH/named"; line_home "$H" installed 0.0.1; serve_asset "$H" "$ASSET"
line_binary "$H/my build/CheLineMCP" "named by the user"
initialize 1 > "$H/in"
line_run "$H" "$PACKAGED" "" CHE_LINE_MCP_BINARY="$H/my build/CheLineMCP"; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/my build/CheLineMCP")"
check_quiet "$H"
check_no_network "$H"

# spectra-scenario: line-plugin-install / The named binary cannot be used / four values
test_case "a CHE_LINE_MCP_BINARY that cannot be used is reported, and nothing else is started"
H="$SCRATCH/named-bad"; line_home "$H" installed 0.0.1; serve_asset "$H" "$ASSET"
echo text > "$H/not-executable"
line_binary "$H/relative/CheLineMCP" "a relative path"
initialize '"two"' > "$H/in"
for value in "$H/missing" "$H/not-executable" "$H/bin" "relative/CheLineMCP"; do
    echo " (${value#"$H/"})"
    (cd "$H" && line_run "$H" "$PINNED" "" CHE_LINE_MCP_BINARY="$value"); RC=$?
    check_status 1 "$RC" "$H"
    check_error "$H" '"two"'
    check_reason "$H" "CHE_LINE_MCP_BINARY"
    check_stderr "$H" "$value"
    check_no_network "$H"
done

# spectra-scenario: line-plugin-install / The plugin carries its own binary / the local package with an older binary in ~/bin
test_case "the binary inside the plugin is started, and nothing is downloaded"
H="$SCRATCH/packaged"; line_home "$H" installed 0.0.1; serve_asset "$H" "$ASSET"
initialize 3 > "$H/in"
line_run "$H" "$PACKAGED" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$SCRATCH/plugin-packaged/server/CheLineMCP")"
check_quiet "$H"
check_no_network "$H"
echo " (server/CheLineMCP is a directory)"
DIRECTORY=$(line_copy "$SCRATCH/plugin-directory"); mkdir -p "$SCRATCH/plugin-directory/server/CheLineMCP"
H="$SCRATCH/packaged-directory"; line_home "$H"
initialize 3 > "$H/in"
line_run "$H" "$DIRECTORY" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/bin/CheLineMCP")"

# spectra-scenario: line-plugin-install / Arguments are given / --setup
test_case "extra arguments are refused"
H="$SCRATCH/arguments"; line_home "$H"; initialize 4 > "$H/in"
for argument in --setup --exports ""; do
    echo " ('$argument')"
    env -i HOME="$H" PATH="$H/fakebin:/usr/bin:/bin" /bin/bash "$PINNED" "$argument" < "$H/in" > "$H/out" 2> "$H/err"; RC=$?
    check_status 64 "$RC" "$H"
    if [ ! -s "$H/out" ] && [ ! -e "$H/started" ]; then pass "nothing on stdout, nothing started"; else fail "stdout: $(head -c 200 "$H/out")"; fi
    check_stderr "$H" "takes no arguments"
done

# spectra-scenario: line-plugin-install / An installed binary of the pinned version / started without a download
test_case "the installed binary of the pinned version is started"
H="$SCRATCH/installed"; line_home "$H"; serve_asset "$H" "$ASSET"
initialize 5 > "$H/in"
line_run "$H" "$PINNED" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/bin/CheLineMCP")"
check_quiet "$H"
check_no_network "$H"

# spectra-scenario: line-plugin-install / Only a build outside ~/bin exists / three places
test_case "a build outside ~/bin is used as it is"
CHECKOUT="$SCRATCH/checkout"; mkdir -p "$CHECKOUT/.claude-plugin"; echo '{}' > "$CHECKOUT/.claude-plugin/marketplace.json"
IN_CHECKOUT=$(line_copy "$CHECKOUT/plugins/che-line-mcp" "$LINE_DESIRED" "$(sha "$ASSET")")
for place in .local/bin Developer/che-msg/che-line-mcp/.build/release checkout; do
    echo " ($place)"
    H="$SCRATCH/build-$(echo "$place" | tr / _)"; line_home "$H" none; serve_asset "$H" "$ASSET"
    RUN=$PINNED BUILD="$H/$place/CheLineMCP"
    if [ "$place" = checkout ]; then RUN=$IN_CHECKOUT BUILD="$CHECKOUT/che-line-mcp/.build/release/CheLineMCP"; fi
    line_binary "$BUILD" "a source build"; cp "$BUILD" "$H/build.before"
    initialize 6 > "$H/in"
    line_run "$H" "$RUN" ""; RC=$?
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$H/build.before")"
    if cmp -s "$BUILD" "$H/build.before"; then pass "the build is unchanged"; else fail "the build was replaced"; fi
    check_no_network "$H"
    if [ -z "$(ls -A "$H/bin")" ]; then pass "nothing written to ~/bin"; else fail "~/bin was written: $(ls -A "$H/bin")"; fi
done
echo " (with one in ~/bin too, that one is started)"
H="$SCRATCH/build-and-installed"; line_home "$H"; line_binary "$H/.local/bin/CheLineMCP" "a source build"
initialize 6 > "$H/in"
line_run "$H" "$IN_CHECKOUT" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/bin/CheLineMCP")"

# spectra-scenario: line-plugin-install / The first request is not initialize / server/discover first
test_case "a first request other than initialize gets method not found"
H="$SCRATCH/discover"; line_home "$H" none
echo '{"jsonrpc":"2.0","id":8,"method":"server/discover"}' > "$H/in"
line_run "$H" "$NOPIN" ""; RC=$?
check_status 1 "$RC" "$H"
if [ "$(grep -c . "$H/out")" = 1 ] && jq -e '.id == 8 and .error.code == -32601' "$H/out" >/dev/null 2>&1; then
    pass "stdout holds one -32601 answer for id 8"
else
    fail "stdout: $(head -c 300 "$H/out")"
fi
check_no_network "$H"

# spectra-scenario: line-plugin-install / The plugin is incomplete / lib/download.sh is missing
test_case "an incomplete plugin says so and starts nothing"
for missing in download.sh startup-error.sh; do
    echo " (without lib/$missing)"
    H="$SCRATCH/incomplete-$missing"; line_home "$H"
    BROKEN=$(line_copy "$SCRATCH/plugin-without-$missing")
    rm -f "$SCRATCH/plugin-without-$missing/lib/$missing"
    initialize 7 > "$H/in"
    line_run "$H" "$BROKEN" ""; RC=$?
    check_status 1 "$RC" "$H"
    # Without startup-error.sh nothing reads the request, so the id is null.
    if [ "$missing" = download.sh ]; then check_error "$H" 7; else check_error "$H" null; fi
    check_reason "$H" "incomplete"
    check_no_network "$H"
done

finish_tests
