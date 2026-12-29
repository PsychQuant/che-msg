#!/bin/bash
# The che-line-mcp wrapper installs a download only after checking its sha256
# (PsychQuant/che-msg#207).
#
# SHA256_PIN is the sha256 of the v$DESIRED_VERSION asset CheLineMCP, and
# counts only while SHA256_PIN_VERSION equals DESIRED_VERSION. Until a release
# carries the asset both are empty, and nothing is downloaded. The download
# itself is lib/download.sh, a byte-identical copy of che-telegram-mcp's,
# whose own tests cover the rest of what it refuses.
#
# Runs copies of the wrapper with a pin set, against private HOMEs and a fake
# curl (tests/che-line-mcp/lib/line_wrapper_harness.sh).
#
# Usage: bash tests/che-line-mcp/test-wrapper-checksum.sh
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/line_wrapper_harness.sh"
line_scratch line-checksum

ASSET="$SCRATCH/asset"; line_binary "$ASSET" "the release asset"
OTHER="$SCRATCH/other"; cp "$ASSET" "$OTHER"; echo '# not what was pinned' >> "$OTHER"
KEPT="$SCRATCH/kept"; line_binary "$KEPT"      # what line_home installs
GOOD=$(sha "$ASSET")

# start <case> <installed|none> <record> <asset file> <pin version> <pin> <id>
start() {
    H="$SCRATCH/$1"; line_home "$H" "$2" "$3"; serve_asset "$H" "$4"
    initialize "$7" > "$H/in"
    line_run "$H" "$(line_copy "$SCRATCH/$1-plugin" "$5" "$6")" "" "$LONG_WAIT"; RC=$?
}
check_no_partial() {   # <home>
    local left
    left=$(ls "$(line_stage "$1")" 2>/dev/null | grep '\.part$')
    if [ -z "$left" ]; then pass "no partial file left"; else fail "left: $left"; fi
}

# spectra-scenario: line-plugin-install / The asset matches the pin / a matching asset
test_case "a download that matches the pin is installed and started"
start match none "" "$ASSET" "$LINE_DESIRED" "$GOOD" 3
check_status 0 "$RC" "$H"
check_installed "$H" "$ASSET"
check_started "$H" "$GOOD"
check_pinned_only "$H"
check_clean "$H"

# spectra-scenario: line-plugin-install / The asset does not match the pin / other bytes and nothing installed
test_case "a download that does not match the pin is not installed"
start mismatch none "" "$OTHER" "$LINE_DESIRED" "$GOOD" 31
check_status 1 "$RC" "$H"
check_error "$H" 31
check_reason "$H" "does not match its sha256"
check_nothing_installed "$H"
check_no_partial "$H"

# spectra-scenario: line-plugin-install / The asset does not match the pin / other bytes and an older binary installed
test_case "a download that does not match leaves the installed binary alone"
start mismatch-keep installed 0.0.1 "$OTHER" "$LINE_DESIRED" "$GOOD" 4
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$KEPT")"
check_fetch_ended "$H"
if [ -s "$H/curl.calls" ]; then pass "the asset was downloaded"; else fail "nothing was downloaded, so nothing was refused"; fi
check_kept "$H" "$KEPT" 0.0.1
check_no_partial "$H"

# spectra-scenario: line-plugin-install / No usable pin / three unusable pins
no_pin() {   # <case> <what> <pin version> <pin> <what the message says>
    test_case "$2: nothing is downloaded"
    start "$1" none "" "$ASSET" "$3" "$4" 51
    check_status 1 "$RC" "$H"
    check_error "$H" 51
    check_reason "$H" "$5"
    check_nothing_installed "$H"
    check_no_network "$H"
}
no_pin nopin "no pin" "" "" "has no sha256 for v$LINE_DESIRED"
check_stderr "$H" "curl -fL -C - $LINE_ASSET_URL -o ~/bin/CheLineMCP.new"
check_stderr "$H" "compare with the sha256 shown for CheLineMCP on the v$LINE_DESIRED release page"
no_pin otherpin "a pin for another version" 0.0.1 "$GOOD" "has no sha256 for v$LINE_DESIRED"
no_pin shortpin "a pin of 63 digits" "$LINE_DESIRED" "${GOOD:1}" "is malformed"

# spectra-scenario: line-plugin-install / No usable pin / no pin and an older binary installed
test_case "no pin and an older binary installed: that one is started"
start nopin-keep installed 0.0.1 "$ASSET" "" "" 52
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$KEPT")"
check_stderr "$H" "has no sha256 for v$LINE_DESIRED"
check_kept "$H" "$KEPT" 0.0.1
check_no_network "$H"

test_case "a missing asset does not fall back to another release"
H="$SCRATCH/missing"; line_home "$H" none; serve_asset "$H" "$ASSET"; echo 404 > "$H/fake-curl/asset.status"
initialize 6 > "$H/in"
line_run "$H" "$(line_copy "$SCRATCH/missing-plugin" "$LINE_DESIRED" "$GOOD")" "" "$LONG_WAIT"; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 6
check_reason "$H" "HTTP 404"
# The install commands on stderr, with the pinned sha256 in the comparison.
check_stderr "$H" "curl -fL -C - $LINE_ASSET_URL -o ~/bin/CheLineMCP.new"
check_stderr "$H" "= $GOOD ] && chmod +x ~/bin/CheLineMCP.new && mv ~/bin/CheLineMCP.new ~/bin/CheLineMCP && echo $LINE_DESIRED > ~/bin/.CheLineMCP.version"
check_nothing_installed "$H"
check_pinned_only "$H"

finish_tests
