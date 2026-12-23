#!/bin/bash
# The che-slack-mcp wrapper installs a download only after checking its sha256
# (PsychQuant/che-msg#107, as #50 decided for che-telegram-mcp).
#
# SHA256_PIN is the sha256 of the v$DESIRED_VERSION asset CheSlackMCP, and
# counts only while SHA256_PIN_VERSION equals DESIRED_VERSION. The download
# itself is lib/download.sh, a byte-identical copy of che-telegram-mcp's,
# whose own tests (tests/che-telegram-mcp/test-wrapper-checksum.sh and
# test-wrapper-download.sh) cover the rest of what it refuses.
#
# Runs copies of the wrapper with a pin set, against private HOMEs and a fake
# curl (tests/lib/slack_wrapper_harness.sh). Nothing reaches the network.
#
# Tests:
#   1. The wrapper pins the sha256 of its DESIRED_VERSION, once each.
#   2. A matching asset is installed, recorded and started; only the asset's
#      own URL is asked for.
#   3. Other bytes, nothing installed: refused, nothing left.
#   4. Other bytes, an older binary installed: that one is kept and started.
#   5.-7. No pin, a pin for another version, a malformed pin: nothing is asked
#      of the network.
#   8. No such asset (HTTP 404): nothing installed, releases/latest not asked.
#
# Usage:
#   bash tests/che-slack-mcp/test-wrapper-checksum.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/slack_wrapper_harness.sh"
slack_scratch slack-checksum

ASSET="$SCRATCH/asset"; slack_binary "$ASSET" "the release asset"
OTHER="$SCRATCH/other"; cp "$ASSET" "$OTHER"; echo '# not what was pinned' >> "$OTHER"
KEPT="$SCRATCH/kept"; slack_binary "$KEPT"      # what slack_home installs
GOOD=$(sha "$ASSET")

# start <case> <installed|none> <record> <asset file> <pin version> <pin> <id>
start() {
    H="$SCRATCH/$1"; slack_home "$H" "$2" "$3"; slack_serve "$H" "$4"
    initialize "$7" > "$H/in"
    slack_run "$H" "$(slack_copy "$SCRATCH/$1-plugin" "$5" "$6")" "" "$LONG_WAIT"; RC=$?
}
check_no_partial() {   # <home>
    local left
    left=$(find "$1/bin" \( -name '*.part' -o -name 'CheSlackMCP.??????' \) 2>/dev/null)
    if [ -z "$left" ]; then pass "no partial file left"; else fail "left: $left"; fi
}

test_case "the wrapper pins the sha256 of its DESIRED_VERSION"
if [ "$(grep -c '^SHA256_PIN_VERSION=' "$SLACK_WRAPPER")" = 1 ] && grep -qx "SHA256_PIN_VERSION=\"$SLACK_DESIRED\"" "$SLACK_WRAPPER"; then
    pass "SHA256_PIN_VERSION is $SLACK_DESIRED"
else
    fail "SHA256_PIN_VERSION: $(grep '^SHA256_PIN_VERSION=' "$SLACK_WRAPPER" || echo missing)"
fi
if [ "$(grep -c '^SHA256_PIN=' "$SLACK_WRAPPER")" = 1 ] && grep -qE '^SHA256_PIN="[0-9a-f]{64}"$' "$SLACK_WRAPPER"; then
    pass "SHA256_PIN is 64 lowercase hex digits"
else
    fail "SHA256_PIN: $(grep '^SHA256_PIN=' "$SLACK_WRAPPER" || echo missing)"
fi

# spectra-scenario: slack-plugin-install / The asset matches the pin / a matching asset
test_case "a download that matches the pin is installed"
start match none "" "$ASSET" "$SLACK_DESIRED" "$GOOD" 3
check_status 0 "$RC" "$H"
check_installed "$H" "$ASSET"
check_started "$H" "$GOOD"
check_pinned_only "$H"

# spectra-scenario: slack-plugin-install / The asset does not match the pin / other bytes and nothing installed
test_case "a download that does not match the pin is not installed"
start mismatch none "" "$OTHER" "$SLACK_DESIRED" "$GOOD" 31
check_status 1 "$RC" "$H"
check_error "$H" 31
check_reason "$H" "does not match its sha256"
check_nothing_installed "$H"
check_no_partial "$H"

# spectra-scenario: slack-plugin-install / The asset does not match the pin / other bytes and an older binary installed
test_case "a download that does not match leaves the installed binary alone"
start mismatch-keep installed 0.0.1 "$OTHER" "$SLACK_DESIRED" "$GOOD" 4
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$KEPT")"
if wait_no_fetch "$H"; then pass "the download has ended"; else fail "the download is still running"; fi
if [ -s "$H/curl.calls" ]; then pass "the asset was downloaded"; else fail "nothing was downloaded, so nothing was refused"; fi
if cmp -s "$H/bin/CheSlackMCP" "$KEPT"; then pass "the installed binary is unchanged"; else fail "the installed binary was replaced"; fi
if [ "$(record_of "$H")" = 0.0.1 ]; then pass "its record still says 0.0.1"; else fail "record: $(record_of "$H")"; fi
check_no_partial "$H"

# spectra-scenario: slack-plugin-install / No usable pin / three unusable pins
no_pin() {   # <case> <what> <pin version> <pin> <what the message says>
    test_case "$2: nothing is downloaded"
    start "$1" none "" "$ASSET" "$3" "$4" 51
    check_status 1 "$RC" "$H"
    check_error "$H" 51
    check_reason "$H" "$5"
    check_nothing_installed "$H"
    check_no_network "$H"
}
no_pin nopin "no pin" "" "" "has no sha256 for v$SLACK_DESIRED"
no_pin otherpin "a pin for another version" 0.0.1 "$GOOD" "has no sha256 for v$SLACK_DESIRED"
no_pin shortpin "a pin of 63 digits" "$SLACK_DESIRED" "${GOOD:1}" "is malformed"

test_case "a missing asset does not fall back to releases/latest"
H="$SCRATCH/missing"; slack_home "$H" none; slack_serve "$H" "$ASSET"; echo 404 > "$H/fake-curl/asset.status"
initialize 6 > "$H/in"
slack_run "$H" "$(slack_copy "$SCRATCH/missing-plugin" "$SLACK_DESIRED" "$GOOD")" "" "$LONG_WAIT"; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 6
check_reason "$H" "HTTP 404"
check_nothing_installed "$H"
check_pinned_only "$H"

finish_tests
