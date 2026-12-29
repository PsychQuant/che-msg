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

# spectra-scenario: line-plugin-install / Only a build outside ~/bin exists / four places
test_case "a build outside ~/bin is used as it is"
CHECKOUT="$SCRATCH/checkout"; mkdir -p "$CHECKOUT/.claude-plugin"; echo '{}' > "$CHECKOUT/.claude-plugin/marketplace.json"
IN_CHECKOUT=$(line_copy "$CHECKOUT/plugins/che-line-mcp" "$LINE_DESIRED" "$(sha "$ASSET")")
for place in .local/bin Developer/che-msg/che-line-mcp/.build/release checkout usr-local-bin; do
    echo " ($place)"
    H="$SCRATCH/build-$(echo "$place" | tr / _)"; line_home "$H" none; serve_asset "$H" "$ASSET"
    RUN=$PINNED BUILD="$H/$place/CheLineMCP"
    if [ "$place" = checkout ]; then RUN=$IN_CHECKOUT BUILD="$CHECKOUT/che-line-mcp/.build/release/CheLineMCP"; fi
    if [ "$place" = usr-local-bin ]; then BUILD="$SCRATCH/plugin/usr-local-bin/CheLineMCP"; fi
    line_binary "$BUILD" "a source build"; cp "$BUILD" "$H/build.before"
    initialize 6 > "$H/in"
    line_run "$H" "$RUN" ""; RC=$?
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$H/build.before")"
    if cmp -s "$BUILD" "$H/build.before"; then pass "the build is unchanged"; else fail "the build was replaced"; fi
    check_no_network "$H"
    check_quiet "$H"
    if [ -z "$(ls -A "$H/bin")" ]; then pass "nothing written to ~/bin"; else fail "~/bin was written: $(ls -A "$H/bin")"; fi
done
rm -r "${SCRATCH:?}/plugin/usr-local-bin"
echo " (with one in ~/bin too, that one is started)"
H="$SCRATCH/build-and-installed"; line_home "$H"; line_binary "$H/.local/bin/CheLineMCP" "a source build"
initialize 6 > "$H/in"
line_run "$H" "$IN_CHECKOUT" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/bin/CheLineMCP")"

# spectra-scenario: line-plugin-install / Builds in several places / all four, then one fewer each time
test_case "builds in several places are taken in the documented order"
H="$SCRATCH/order"; line_home "$H" none; serve_asset "$H" "$ASSET"; initialize 6 > "$H/in"
PLACES=("$CHECKOUT/che-line-mcp/.build/release" "$CHECKOUT/plugins/che-line-mcp/usr-local-bin" "$H/.local/bin" "$H/Developer/che-msg/che-line-mcp/.build/release")
for place in "${PLACES[@]}"; do line_binary "$place/CheLineMCP" "a build in $place"; done
for place in "${PLACES[@]}"; do
    echo " (${place#"$SCRATCH/"})"
    rm -f "$H/started"
    line_run "$H" "$IN_CHECKOUT" ""; RC=$?
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$place/CheLineMCP")"
    rm "$place/CheLineMCP"
done
check_no_network "$H"

# spectra-scenario: line-plugin-install / The plugin lies in something other than the repository / no marketplace.json
test_case "a build next to the plugin counts only in a repository with a marketplace.json"
H="$SCRATCH/no-marketplace"; line_home "$H" none; initialize 6 > "$H/in"
ELSEWHERE=$(line_copy "$SCRATCH/elsewhere/plugins/che-line-mcp")
line_binary "$SCRATCH/elsewhere/che-line-mcp/.build/release/CheLineMCP" "not the repository's"
line_run "$H" "$ELSEWHERE" ""; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 6

# spectra-scenario: line-plugin-install / ~/bin/CheLineMCP is not a file / a directory with a current record
test_case "a directory ~/bin/CheLineMCP is named as the reason"
for kind in directory link; do
    echo " ($kind)"
    H="$SCRATCH/is-$kind"; line_home "$H" none; serve_asset "$H" "$ASSET"; initialize 14 > "$H/in"
    mkdir "$H/a-directory"
    if [ "$kind" = link ]; then ln -s ../a-directory "$H/bin/CheLineMCP"; else mkdir "$H/bin/CheLineMCP"; fi
    echo "$LINE_DESIRED" > "$H/bin/.CheLineMCP.version"
    line_run "$H" "$PINNED" "" "$LONG_WAIT"; RC=$?
    check_status 1 "$RC" "$H"
    check_error "$H" 14
    check_reason "$H" "~/bin/CheLineMCP is not a file"
    check_stderr "$H" "~/bin/CheLineMCP is not a file"
    check_no_network "$H"
    if [ -d "$H/bin/CheLineMCP" ]; then pass "it is still there"; else fail "it was removed"; fi
done
echo " (with an older build elsewhere, that one is started)"
H="$SCRATCH/is-directory-build"; line_home "$H" none; serve_asset "$H" "$ASSET"; initialize 14 > "$H/in"
mkdir "$H/bin/CheLineMCP"; line_binary "$H/.local/bin/CheLineMCP" "a source build" "che-line-mcp 0.6.0-dev"
line_run "$H" "$PINNED" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$H/.local/bin/CheLineMCP")"
check_stderr "$H" "~/bin/CheLineMCP is not a file"
check_no_network "$H"

# spectra-scenario: line-plugin-install / macOS is older than 15 / macOS 14.6 and four kinds of binary
test_case "on macOS 14 nothing is started or downloaded, and the reason is given"
for kind in none installed named packaged; do
    echo " ($kind)"
    H="$SCRATCH/macos-$kind"; line_home "$H" none; serve_asset "$H" "$ASSET"; echo 14.6.1 > "$H/macos"
    initialize '"old"' > "$H/in"; RUN=$PINNED NAMED=
    case "$kind" in
        installed) line_binary "$H/bin/CheLineMCP" ;;
        named) line_binary "$H/named"; NAMED="$H/named" ;;
        packaged) RUN=$PACKAGED ;;
    esac
    line_run "$H" "$RUN" "" CHE_LINE_MCP_BINARY="$NAMED"; RC=$?
    check_status 1 "$RC" "$H"
    check_error "$H" '"old"'
    check_reason "$H" "needs macOS 15 or later, and this Mac has macOS 14"
    check_stderr "$H" "needs macOS 15 or later"
    check_no_network "$H"
done
for version in 15.0 ""; do
    echo " (macOS '$version')"
    H="$SCRATCH/macos-ok-$version"; line_home "$H"; echo "$version" > "$H/macos"; initialize 5 > "$H/in"
    line_run "$H" "$PINNED" ""; RC=$?
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$H/bin/CheLineMCP")"
done

# spectra-scenario: line-plugin-install / There is no jq 1.7 or later / jq 1.6 only
test_case "without jq 1.7 or later the error has the id null"
H="$SCRATCH/old-jq"; line_home "$H" none; initialize 15 > "$H/in"
OLD_JQ=$(line_copy "$SCRATCH/plugin-old-jq")
perl -pi -e 's{^STARTUP_SYSTEM_JQ=.*}{STARTUP_SYSTEM_JQ=/nonexistent/jq}' "$SCRATCH/plugin-old-jq/lib/startup-error.sh"
printf '#!/bin/bash\n[ "$1" = --version ] && echo jq-1.6\n' > "$H/fakebin/jq"; chmod +x "$H/fakebin/jq"
line_run "$H" "$OLD_JQ" ""; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" null
check_reason "$H" "has no sha256"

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
