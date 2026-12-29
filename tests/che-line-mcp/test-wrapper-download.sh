#!/bin/bash
# The che-line-mcp wrapper's download never holds up or blocks a start
# (PsychQuant/che-msg#207).
#
# The download runs in the background under a kernel lock (lib/download.sh,
# shared with che-telegram-mcp, whose tests cover its retries and what it
# refuses).
#
# Runs copies of the wrapper that pin the fake asset, against private HOMEs
# and a fake curl (tests/che-line-mcp/lib/line_wrapper_harness.sh).
#
# Usage: bash tests/che-line-mcp/test-wrapper-download.sh
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/line_wrapper_harness.sh"
line_scratch line-download

ASSET="$SCRATCH/asset"; line_binary "$ASSET" "the release asset"
# Big enough that a cut-off transfer shows.
for i in $(seq 1 1024); do printf '# padding %04d ..................................................\n' "$i"; done >> "$ASSET"
GOOD=$(sha "$ASSET")
COPY=$(line_copy "$SCRATCH/plugin" "$LINE_DESIRED" "$GOOD")
INSTALLED="$SCRATCH/installed"; line_binary "$INSTALLED"      # what line_home installs
SLOW=8
LIMIT=5

# spectra-scenario: line-plugin-install / An older binary is installed / the older binary starts during an 8-second download
test_case "an older installed binary starts at once while the download goes on"
H="$SCRATCH/handover"; line_home "$H" installed 0.0.1; serve_asset "$H" "$ASSET"; echo "$SLOW" > "$H/fake-curl/asset.delay"
initialize 1 > "$H/in"; T0=$(now)
line_run "$H" "$COPY" ""; RC=$?; T=$(since "$T0")
check_status 0 "$RC" "$H"
if within "$T" "$LIMIT"; then pass "started and ended after ${T} s (limit $LIMIT s)"; else fail "took ${T} s (limit $LIMIT s)"; fi
check_started "$H" "$(sha "$INSTALLED")"
check_stderr "$H" "running the installed binary"
check_fetch_ended "$H" $((SLOW + 15))
check_installed "$H" "$ASSET"
check_clean "$H"
echo " (the next start)"
rm -f "$H/started"
line_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$GOOD"

# spectra-scenario: line-plugin-install / Nothing is installed and the download is slow / a first start during an 8-second download
test_case "with nothing installed the start answers soon and the download goes on"
H="$SCRATCH/first"; line_home "$H" none; serve_asset "$H" "$ASSET"; echo "$SLOW" > "$H/fake-curl/asset.delay"
initialize 2 > "$H/in"; T0=$(now)
# Job control puts the wrapper in a process group of its own, as Claude Code
# does; the group is stopped the moment the answer is there.
set -m; line_spawn "$H" "$COPY" ""; W=$!; set +m
wait_until 30 test -s "$H/out"; T=$(since "$T0")
kill -TERM -- "-$W" 2>/dev/null
wait "$W" 2>/dev/null
if within "$T" "$LIMIT"; then pass "answered after ${T} s (limit $LIMIT s)"; else fail "answered after ${T} s (limit $LIMIT s)"; fi
check_error "$H" 2
check_reason "$H" "in the background"
if [ ! -e "$H/bin/CheLineMCP" ]; then pass "nothing installed yet"; else fail "already installed"; fi
check_fetch_ended "$H" $((SLOW + 15))
check_installed "$H" "$ASSET"

# spectra-scenario: line-plugin-install / The wrapper is terminated while it waits / SIGTERM during a 20-second wait
test_case "SIGTERM ends a waiting wrapper at once"
H="$SCRATCH/sigterm"; line_home "$H" none; serve_asset "$H" "$ASSET"; echo "$SLOW" > "$H/fake-curl/asset.delay"
initialize 3 > "$H/in"
line_spawn "$H" "$COPY" "" CHE_LINE_MCP_INSTALL_WAIT=20; W=$!
if wait_until 10 grep -q 'releases/download' "$H/curl.calls"; then pass "the transfer has begun"; else fail "no transfer began"; fi
T0=$(now); kill -TERM "$W"; wait "$W" 2>/dev/null; RC=$?; T=$(since "$T0")
if [ "$RC" -ne 0 ] && within "$T" 2; then pass "it had exited after ${T} s"; else fail "exit status $RC, ${T} s after SIGTERM"; fi
wait_no_fetch "$H" $((SLOW + 15)) || fail "the download is still running"

# spectra-scenario: line-plugin-install / A download is killed / SIGKILL during a transfer
test_case "a download killed with SIGKILL blocks no later start"
H="$SCRATCH/sigkill"; line_home "$H" none; serve_asset "$H" "$ASSET"; echo 1000 > "$H/fake-curl/asset.cuts"
echo 2 > "$H/fake-curl/asset.delay"
initialize 4 > "$H/in"
line_spawn "$H" "$COPY" "" CHE_LINE_MCP_INSTALL_WAIT=20; W=$!
PART="$(line_stage "$H")/CheLineMCP.$LINE_DESIRED.part"
if wait_until 15 test -s "$PART"; then pass "part of the asset has arrived"; else fail "no partial file at $PART"; fi
# The download is the leader of its own session, so its group is it and curl.
FETCH=$(pgrep -f "download\\.sh fetch .* $H/bin( |\$)" | head -1)
if [ -n "$FETCH" ]; then kill -KILL -- "-$FETCH"; pass "the download was killed"; else fail "no download process found"; fi
kill -KILL "$W" 2>/dev/null; wait "$W" 2>/dev/null
rm -f "$H/fake-curl/asset.delay" "$H/fake-curl/asset.cuts" "$H/started" "$H/out"
if [ ! -e "$H/bin/CheLineMCP" ]; then pass "nothing was installed"; else fail "something was installed"; fi
line_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 0 "$RC" "$H"
check_installed "$H" "$ASSET"
check_started "$H" "$GOOD"
check_clean "$H"

# spectra-scenario: line-plugin-install / Two starts at once / two starts and one download
test_case "two starts at once install one complete binary"
H="$SCRATCH/race"; line_home "$H" none; serve_asset "$H" "$ASSET"; echo 2 > "$H/fake-curl/asset.delay"
initialize 5 > "$H/in"
line_spawn "$H" "$COPY" .1 "$LONG_WAIT"; W1=$!
line_spawn "$H" "$COPY" .2 "$LONG_WAIT"; W2=$!
wait "$W1"; RC1=$?; wait "$W2"; RC2=$?
if [ "$RC1" = 0 ] && [ "$RC2" = 0 ]; then pass "both starts exit 0"; else fail "exit statuses $RC1 and $RC2: $(head -c 300 "$H/err.1") | $(head -c 300 "$H/err.2")"; fi
if [ "$(grep -c . "$H/started" 2>/dev/null)" = 2 ] && [ "$(grep -cx "$GOOD" "$H/started")" = 2 ]; then pass "both ran the complete asset"; else fail "ran: $(cat "$H/started" 2>/dev/null | tr '\n' ' ')"; fi
if [ "$(urls "$H" | grep -c .)" = 1 ]; then pass "the asset was asked for once"; else fail "asked for: $(urls "$H" | tr '\n' ' ')"; fi
check_installed "$H" "$ASSET"
check_clean "$H"

test_case "a download that is already running is not started twice"
H="$SCRATCH/held"; line_home "$H" none; serve_asset "$H" "$ASSET"
mkdir -m 700 "$(line_stage "$H")"
HOLDER=$(hold_lock "$(line_stage "$H")/CheLineMCP.lock")
wait_until 5 test -e "$(line_stage "$H")/CheLineMCP.lock" || fail "the lock is not held"
initialize 11 > "$H/in"
line_run "$H" "$COPY" "" CHE_LINE_MCP_INSTALL_WAIT=1; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 11
check_reason "$H" "in the background"
if [ ! -e "$H/curl.calls" ]; then pass "curl was not called"; else fail "curl was called"; fi
kill "$HOLDER"

check_blames_bin() {   # <home> <file with the reason>
    if grep -qF 'it cannot write to ~/bin' "$2"; then pass "the reason is ~/bin"; else fail "~/bin is not named as the reason: $(head -c 400 "$2")"; fi
    if grep -qE 'rm -rf|staging directory' "$1/out" "$1/err"; then fail "the staging directory is blamed"; else pass "the staging directory is not blamed"; fi
}
# spectra-scenario: line-plugin-install / ~/bin cannot be written and nothing is installed / read-only, or a file
for kind in read-only file; do
    test_case "nothing installed and ~/bin cannot be written ($kind)"
    H="$SCRATCH/bin-$kind"; line_home "$H" none; serve_asset "$H" "$ASSET"
    initialize 12 > "$H/in"; : > "$H/out"; : > "$H/err"
    case "$kind" in
        read-only) chmod 555 "$H/bin" ;;
        file) rmdir "$H/bin"; echo mine > "$H/bin" ;;
    esac
    line_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
    chmod 755 "$H/bin"
    check_status 1 "$RC" "$H"
    check_error "$H" 12
    check_blames_bin "$H" "$H/out"
    check_no_network "$H"
done

# spectra-scenario: line-plugin-install / ~/bin cannot be written and an older binary is installed / version 0.0.1 in a read-only ~/bin
test_case "an older binary in a ~/bin that cannot be written"
H="$SCRATCH/bin-older"; line_home "$H" installed 0.0.1; serve_asset "$H" "$ASSET"; chmod 555 "$H/bin"
initialize 13 > "$H/in"
line_run "$H" "$COPY" ""; RC=$?
chmod 755 "$H/bin"
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
check_blames_bin "$H" "$H/err"
check_no_network "$H"

finish_tests
