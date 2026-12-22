#!/bin/bash
# When the che-slack-mcp wrapper downloads the binary (PsychQuant/che-msg#149).
#
# The wrapper pins DESIRED_VERSION and reads the installed version from
# ~/bin/.CheSlackMCP.version. Up to plugin 0.1.1 it downloaded whenever the two
# differed, so a session that still ran an older plugin put the older binary
# back over a newer one, as the che-telegram-mcp wrappers did before
# PsychQuant/che-msg#83. It now downloads only when no binary is installed, or
# when the record of the one in ~/bin is older, missing or not x.y.z.
# version_at_least and read_version_record themselves are tested in
# tests/che-telegram-mcp/test-wrapper-version-decision.sh; both plugins carry
# the same lib/download.sh.
#
# Runs copies of the wrapper that pin the fake asset, against private HOMEs
# and a fake curl (tests/lib/slack_wrapper_harness.sh).
#
# Tests:
#   1. A record newer than the pin: the binary is started, and neither a
#      message, a staging directory nor a request says that a download began;
#      binary and record stay. A next minor version of two digits (0.10.0
#      after 0.9.0) and a record with a CR count as newer too.
#   2. A record equal to the pin: the same.
#   3. A record older than the pin: the asset is installed, and stderr names
#      both versions.
#   4. A record that is missing or not x.y.z: the asset is installed, and
#      stderr says so instead of naming a version.
#   5. A newer record without a binary: the asset is installed.
#   6. A newer version installed by hand while a download runs is kept.
#
# Usage:
#   bash tests/che-slack-mcp/test-wrapper-version-decision.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/slack_wrapper_harness.sh"
slack_scratch slack-version

ASSET="$SCRATCH/asset"; slack_binary "$ASSET" "the release asset"
COPY=$(slack_copy "$SCRATCH/plugin" "$SLACK_DESIRED" "$(sha "$ASSET")")
INSTALLED="$SCRATCH/installed"; slack_binary "$INSTALLED"      # what slack_home installs
NEWER="$(( ${SLACK_DESIRED%%.*} + 1 )).0.0"

# start <name> <record, printf %b> <wrapper>: a HOME with an installed binary and that
# record, served the asset, and one start of the wrapper that has ended,
# download included; sets H and RC.
start() {
    H="$SCRATCH/$1"; slack_home "$H"; slack_serve "$H" "$ASSET"
    printf '%b' "$2" > "$H/bin/.CheSlackMCP.version"
    initialize 1 > "$H/in"
    slack_run "$H" "$3" ""; RC=$?
    if ! wait_no_fetch "$H"; then fail "the download is still running"; fi
}
check_kept() {   # <home> <record, printf %b>
    check_status 0 "$RC" "$1"
    check_started "$1" "$(sha "$INSTALLED")"
    if [ ! -s "$1/err" ]; then pass "stderr is empty"; else fail "stderr: $(head -c 300 "$1/err")"; fi
    if [ ! -e "$(slack_stage "$1")" ]; then pass "no staging directory"; else fail "a download was started: $(cat "$(slack_stage "$1")"/*.log 2>/dev/null | head -c 300)"; fi
    check_no_network "$1"
    if cmp -s "$1/bin/CheSlackMCP" "$INSTALLED"; then pass "the installed binary is kept"; else fail "the binary was replaced"; fi
    if [ "$(cat "$1/bin/.CheSlackMCP.version")" = "$(printf '%b' "$2")" ]; then pass "its record is unchanged"; else fail "record: $(record_of "$1")"; fi
}
check_replaced() {   # <home> <what stderr must say>
    check_status 0 "$RC" "$1"
    check_started "$1" "$(sha "$INSTALLED")"
    if grep -qF -- "$2" "$1/err"; then pass "stderr says \"$2\""; else fail "stderr does not say \"$2\": $(head -c 300 "$1/err")"; fi
    check_installed "$1" "$ASSET"
}

# spectra-scenario: slack-plugin-install / The installed version is newer than the pin / a record one major version ahead
test_case "a newer installed binary is kept ($NEWER, pin $SLACK_DESIRED)"
start newer "$NEWER\n" "$COPY"
check_kept "$H" "$NEWER\n"
echo " (record with a CR)"
start newer-cr "$NEWER\r\n" "$COPY"
check_kept "$H" "$NEWER\r\n"
echo " (0.10.0 installed, pin 0.9.0)"
OLD_PLUGIN=$(slack_copy "$SCRATCH/plugin-0.9.0" 0.9.0 "$(sha "$ASSET")")
perl -pi -e 's/^DESIRED_VERSION=.*/DESIRED_VERSION="0.9.0"/' "$OLD_PLUGIN"
start two-digits "0.10.0\n" "$OLD_PLUGIN"
check_kept "$H" "0.10.0\n"

test_case "an installed binary of the pinned version is kept"
start equal "$SLACK_DESIRED\n" "$COPY"
check_kept "$H" "$SLACK_DESIRED\n"

test_case "an older installed binary is replaced"
start older "0.0.1\n" "$COPY"
check_replaced "$H" "plugin wants v$SLACK_DESIRED, installed is v0.0.1"

# spectra-scenario: slack-plugin-install / The version record cannot be read as a version / no record, an empty one, and three that are not x.y.z
test_case "a missing or unreadable version record is downloaded over"
for record in "" "latest\n" "v$NEWER\n" "$NEWER\n$NEWER\n"; do
    echo " (record '$record')"
    start "malformed-$(printf '%s' "$record" | tr -c 'a-z0-9' _)" "$record" "$COPY"
    check_replaced "$H" "the version record is missing or not x.y.z"
done
echo " (no record)"
H="$SCRATCH/no-record"; slack_home "$H"; slack_serve "$H" "$ASSET"; rm "$H/bin/.CheSlackMCP.version"
initialize 2 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
if ! wait_no_fetch "$H"; then fail "the download is still running"; fi
check_replaced "$H" "the version record is missing or not x.y.z"

test_case "a newer record without a binary installs the pinned version"
H="$SCRATCH/record-only"; slack_home "$H" none; slack_serve "$H" "$ASSET"
echo "$NEWER" > "$H/bin/.CheSlackMCP.version"
initialize 3 > "$H/in"
slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$ASSET")"
check_installed "$H" "$ASSET"

# spectra-scenario: slack-plugin-install / A newer version is installed during a download / installed by hand during a 4-second download
test_case "a newer version installed during a download is kept"
H="$SCRATCH/meanwhile"; slack_home "$H" installed 0.0.1; slack_serve "$H" "$ASSET"; echo 4 > "$H/fake-curl/asset.delay"
BY_HAND="$SCRATCH/by-hand"; slack_binary "$BY_HAND" "installed by hand"
initialize 4 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
if wait_until 10 test -s "$H/curl.calls"; then pass "the download is running"; else fail "no download was started"; fi
# As the README's "Manual install" does it: the file, then its record.
cp "$BY_HAND" "$H/bin/CheSlackMCP.new" && mv "$H/bin/CheSlackMCP.new" "$H/bin/CheSlackMCP" && echo "$NEWER" > "$H/bin/.CheSlackMCP.version"
if wait_no_fetch "$H" 20; then pass "the download ended"; else fail "the download is still running"; fi
if cmp -s "$H/bin/CheSlackMCP" "$BY_HAND"; then pass "the newer binary is kept"; else fail "the newer binary was replaced"; fi
if [ "$(record_of "$H")" = "$NEWER" ]; then pass "its record is unchanged"; else fail "record: $(record_of "$H")"; fi
check_clean "$H"

finish_tests
