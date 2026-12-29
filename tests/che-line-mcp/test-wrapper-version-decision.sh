#!/bin/bash
# When the che-line-mcp wrapper downloads the binary (PsychQuant/che-msg#207).
#
# It pins DESIRED_VERSION and reads the installed version from
# ~/bin/.CheLineMCP.version. It downloads only when no binary is found, when
# the record of the one in ~/bin is older, missing or not x.y.z, or when the
# build found in another place reports such a version for --version; so a
# session that still runs an older plugin does not put its version back.
# version_at_least and read_version_record themselves are tested in
# tests/che-telegram-mcp/test-wrapper-version-decision.sh.
#
# Runs copies of the wrapper that pin the fake asset, against private HOMEs
# and a fake curl (tests/che-line-mcp/lib/line_wrapper_harness.sh).
#
# Usage: bash tests/che-line-mcp/test-wrapper-version-decision.sh
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/line_wrapper_harness.sh"
line_scratch line-version

ASSET="$SCRATCH/asset"; line_binary "$ASSET" "the release asset"
COPY=$(line_copy "$SCRATCH/plugin" "$LINE_DESIRED" "$(sha "$ASSET")")
INSTALLED="$SCRATCH/installed"; line_binary "$INSTALLED"      # what line_home installs
NEWER="$(( ${LINE_DESIRED%%.*} + 1 )).0.0"

# start <name> <record, printf %b> <wrapper>: a HOME with an installed binary
# and that record, and one start that has ended, download included; sets H, RC.
start() {
    H="$SCRATCH/$1"; line_home "$H"; serve_asset "$H" "$ASSET"
    printf '%b' "$2" > "$H/bin/.CheLineMCP.version"
    initialize 1 > "$H/in"
    line_run "$H" "$3" ""; RC=$?
    wait_no_fetch "$H" || fail "the download is still running"
}
check_not_downloaded() {   # <record>
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$INSTALLED")"
    check_quiet "$H"
    check_no_network "$H"
    check_kept "$H" "$INSTALLED" "$1"
}
check_replaced() {   # <what stderr must say>
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$INSTALLED")"
    check_stderr "$H" "$1"
    check_installed "$H" "$ASSET"
}

# spectra-scenario: line-plugin-install / The installed version is newer than the pin / a record one major version ahead
test_case "a newer installed binary is kept ($NEWER, pin $LINE_DESIRED)"
start newer "$NEWER\n" "$COPY"
check_not_downloaded "$NEWER"
echo " (0.10.0 installed, pin 0.9.0)"
OLD_PLUGIN=$(line_copy "$SCRATCH/plugin-0.9.0" 0.9.0 "$(sha "$ASSET")")
perl -pi -e 's/^DESIRED_VERSION=.*/DESIRED_VERSION="0.9.0"/' "$OLD_PLUGIN"
start two-digits "0.10.0\n" "$OLD_PLUGIN"
check_not_downloaded "0.10.0"

test_case "an older installed binary is replaced after the start"
start older "0.0.1\n" "$COPY"
check_replaced "plugin wants v$LINE_DESIRED, installed is v0.0.1"

# spectra-scenario: line-plugin-install / The version record cannot be read as a version / no record, an empty one, and four that are not x.y.z
test_case "a missing or unreadable version record is downloaded over"
for record in "" "latest\n" "v$NEWER\n" "0.6.0-dev\n" "$NEWER\n$NEWER\n"; do
    echo " (record '$record')"
    start "malformed-$(printf '%s' "$record" | tr -c 'a-z0-9' _)" "$record" "$COPY"
    check_replaced "the version record is missing or not x.y.z"
done
echo " (no record)"
H="$SCRATCH/no-record"; line_home "$H"; serve_asset "$H" "$ASSET"; rm "$H/bin/.CheLineMCP.version"
initialize 2 > "$H/in"
line_run "$H" "$COPY" ""; RC=$?
wait_no_fetch "$H" || fail "the download is still running"
check_replaced "the version record is missing or not x.y.z"

# outside <name> <version line> <wrapper>: a HOME whose only binary is in
# ~/.local/bin, and one start that has ended, download included; sets H, RC, T.
outside() {
    H="$SCRATCH/outside-$1"; line_home "$H" none; serve_asset "$H" "$ASSET"
    line_binary "$H/.local/bin/CheLineMCP" "a build" "$2"; cp "$H/.local/bin/CheLineMCP" "$H/build.before"
    initialize 6 > "$H/in"; T=$(now)
    line_run "$H" "$3" ""; RC=$?; T=$(since "$T")
    wait_no_fetch "$H" || fail "the download is still running"
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$H/build.before")"
    if cmp -s "$H/.local/bin/CheLineMCP" "$H/build.before"; then pass "the build is unchanged"; else fail "the build was changed"; fi
    if [ ! -s "$H/probe.stdin" ]; then pass "--version got none of the client's stdin"; else fail "--version read the client's stdin"; fi
}
# spectra-scenario: line-plugin-install / A build outside ~/bin is older than the pin / 0.6.0-dev in ~/.local/bin, and four more answers
test_case "an older build outside ~/bin is started, and the pinned version is installed for the next start"
for answer in "che-line-mcp 0.6.0-dev" "che-line-mcp 0.0.1" "" "$NEWER" hang; do
    echo " ('$answer')"
    outside "old-$(printf '%s' "$answer" | tr -c 'a-z0-9' _)" "$answer" "$COPY"
    if within "$T" 6; then pass "started after ${T} s"; else fail "started only after ${T} s"; fi
    check_stderr "$H" "plugin wants v$LINE_DESIRED"
    check_stderr "$H" "$H/.local/bin/CheLineMCP"
    check_pinned_only "$H"
    check_installed "$H" "$ASSET"
    check_clean "$H"
    rm -f "$H/started" "$H/curl.calls"
    line_run "$H" "$COPY" ""; RC=$?
    check_status 0 "$RC" "$H"
    check_started "$H" "$(sha "$ASSET")"
    check_quiet "$H"
done

# spectra-scenario: line-plugin-install / A build outside ~/bin is as new as the pin / the pinned version and a newer one
test_case "a build outside ~/bin of the pinned or a newer version is left as it is"
for version in "$LINE_DESIRED" "$NEWER"; do
    echo " ($version)"
    outside "new-$version" "che-line-mcp $version" "$COPY"
    check_quiet "$H"
    check_no_network "$H"
    check_nothing_installed "$H"
done

# spectra-scenario: line-plugin-install / A build outside ~/bin is older and there is no pin / 0.6.0-dev without a pin
test_case "an older build outside ~/bin without a pin: only a message"
outside nopin "che-line-mcp 0.6.0-dev" "$(line_copy "$SCRATCH/plugin-nopin")"
check_stderr "$H" "has no sha256 for v$LINE_DESIRED"
check_no_network "$H"
check_nothing_installed "$H"

test_case "a newer record without a binary installs the pinned version"
H="$SCRATCH/record-only"; line_home "$H" none; serve_asset "$H" "$ASSET"
echo "$NEWER" > "$H/bin/.CheLineMCP.version"
initialize 3 > "$H/in"
line_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$ASSET")"
check_installed "$H" "$ASSET"

# spectra-scenario: line-plugin-install / A newer version is installed during a download / installed by hand during a 4-second download
test_case "a newer version installed during a download is kept"
H="$SCRATCH/meanwhile"; line_home "$H" installed 0.0.1; serve_asset "$H" "$ASSET"; echo 4 > "$H/fake-curl/asset.delay"
BY_HAND="$SCRATCH/by-hand"; line_binary "$BY_HAND" "installed by hand"
initialize 4 > "$H/in"
line_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
if wait_until 10 test -s "$H/curl.calls"; then pass "the download is running"; else fail "no download was started"; fi
# As the README's manual install does it: the file, then its record.
cp "$BY_HAND" "$H/bin/CheLineMCP.new" && mv "$H/bin/CheLineMCP.new" "$H/bin/CheLineMCP" && echo "$NEWER" > "$H/bin/.CheLineMCP.version"
check_fetch_ended "$H" 20
check_kept "$H" "$BY_HAND" "$NEWER"
check_clean "$H"

finish_tests
