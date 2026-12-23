#!/bin/bash
# The che-slack-mcp wrapper's download never holds up or blocks a start, and
# what earlier wrappers left in ~/bin is cleaned up safely
# (PsychQuant/che-msg#107).
#
# Up to plugin 0.1.1 the wrapper downloaded on the startup path (SIGTERM
# waited for curl), a start killed with SIGKILL left its temporary file in
# ~/bin, and a stale install lock could be taken over twice. The download now
# runs in the background under a kernel lock (lib/download.sh, shared with
# che-telegram-mcp, whose tests cover its retries and what it refuses).
#
# Runs copies of the wrapper that pin the fake asset, against private HOMEs
# and a fake curl (tests/lib/slack_wrapper_harness.sh).
#
# Tests:
#   1. An older binary installed: started within 5 s of an 8 s download, which
#      then installs the asset.
#   2. Nothing installed: the start answers within 5 s that the download goes
#      on; the download survives SIGTERM to the wrapper's process group.
#   3. SIGTERM while the wrapper waits for a first download ends it at once.
#   4. SIGKILL during a transfer: the next start resumes and installs.
#   5. Two starts at once: one download, both start the complete asset.
#   6. A download already running (its lock held) is not started twice: the
#      start says so and exits; once the lock is free, the next one installs.
#   7. A move that fails writes no version record and keeps an installed
#      binary.
#   8. Old leftovers of earlier wrappers are removed.
#   9. Recent leftovers, links and other files are kept, and a lock an earlier
#      wrapper holds is not waited for.
#  10. The version record earlier wrappers wrote is accepted.
#  11. A ~/bin that cannot be written is named as the reason, with no advice to
#      remove a staging directory. Nothing installed: ~/bin of mode 555 (without
#      and with a staging directory), a file, or missing in a read-only HOME.
#      An older binary installed: ~/bin of mode 555.
#  12. CHE_SLACK_MCP_INSTALL_WAIT is read in a locale whose collation order is
#      not ASCII's.
#
# Usage:
#   bash tests/che-slack-mcp/test-wrapper-download.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/slack_wrapper_harness.sh"
slack_scratch slack-download

ASSET="$SCRATCH/asset"; slack_binary "$ASSET" "the release asset"
# Big enough that a cut-off transfer shows.
for i in $(seq 1 1024); do printf '# padding %04d ..................................................\n' "$i"; done >> "$ASSET"
GOOD=$(sha "$ASSET")
COPY=$(slack_copy "$SCRATCH/plugin" "$SLACK_DESIRED" "$GOOD")
INSTALLED="$SCRATCH/installed"; slack_binary "$INSTALLED"      # what slack_home installs
SLOW=8
LIMIT=5

# age <seconds> <path>...: sets the modification time that far in the past.
age() {
    python3 -c 'import os, sys, time
t = time.time() - int(sys.argv[1])
for p in sys.argv[2:]:
    os.utime(p, (t, t), follow_symlinks=False)' "$@"
}
check_fetch_ended() { if wait_no_fetch "$1" $((SLOW + 15)); then pass "the download ended"; else fail "the download is still running"; fi; }

# spectra-scenario: slack-plugin-install / An older binary is installed / the older binary starts during an 8-second download
test_case "an older installed binary starts at once while the download goes on"
H="$SCRATCH/handover"; slack_home "$H" installed 0.0.1; slack_serve "$H" "$ASSET"; echo "$SLOW" > "$H/fake-curl/asset.delay"
initialize 1 > "$H/in"; T0=$(now)
slack_run "$H" "$COPY" ""; RC=$?; T=$(since "$T0")
check_status 0 "$RC" "$H"
if within "$T" "$LIMIT"; then pass "started and ended after ${T} s (limit $LIMIT s)"; else fail "took ${T} s (limit $LIMIT s)"; fi
check_started "$H" "$(sha "$INSTALLED")"
if grep -q 'running the installed binary' "$H/err"; then pass "stderr says the installed binary is running"; else fail "stderr: $(head -c 300 "$H/err")"; fi
check_fetch_ended "$H"
check_installed "$H" "$ASSET"
check_clean "$H"

# spectra-scenario: slack-plugin-install / Nothing is installed and the download is slow / a first start during an 8-second download
test_case "with nothing installed the start answers soon and the download goes on"
H="$SCRATCH/first"; slack_home "$H" none; slack_serve "$H" "$ASSET"; echo "$SLOW" > "$H/fake-curl/asset.delay"
initialize 2 > "$H/in"; T0=$(now)
# Job control puts the wrapper in a process group of its own, as Claude Code
# does; the group is stopped the moment the answer is there.
set -m; slack_spawn "$H" "$COPY" ""; W=$!; set +m
wait_until 30 test -s "$H/out"; T=$(since "$T0")
kill -TERM -- "-$W" 2>/dev/null
wait "$W" 2>/dev/null
if within "$T" "$LIMIT"; then pass "answered after ${T} s (limit $LIMIT s)"; else fail "answered after ${T} s (limit $LIMIT s)"; fi
check_error "$H" 2
check_reason "$H" "in the background"
if [ ! -e "$H/bin/CheSlackMCP" ]; then pass "nothing installed yet"; else fail "already installed"; fi
check_fetch_ended "$H"
check_installed "$H" "$ASSET"

# spectra-scenario: slack-plugin-install / The wrapper is terminated while it waits / SIGTERM during a 20-second wait
test_case "SIGTERM ends a waiting wrapper at once"
H="$SCRATCH/sigterm"; slack_home "$H" none; slack_serve "$H" "$ASSET"; echo "$SLOW" > "$H/fake-curl/asset.delay"
initialize 3 > "$H/in"
slack_spawn "$H" "$COPY" "" CHE_SLACK_MCP_INSTALL_WAIT=20; W=$!
if wait_until 10 grep -q 'releases/download' "$H/curl.calls"; then pass "the transfer has begun"; else fail "no transfer began"; fi
T0=$(now); kill -TERM "$W"; wait "$W" 2>/dev/null; RC=$?; T=$(since "$T0")
if [ "$RC" -ne 0 ] && within "$T" 2; then pass "it had exited after ${T} s"; else fail "exit status $RC, ${T} s after SIGTERM"; fi
wait_no_fetch "$H" $((SLOW + 15)) || fail "the download is still running"

# spectra-scenario: slack-plugin-install / A download is killed / SIGKILL during a transfer
test_case "a download killed with SIGKILL blocks no later start"
H="$SCRATCH/sigkill"; slack_home "$H" none; slack_serve "$H" "$ASSET"; echo 1000 > "$H/fake-curl/asset.cuts"
echo 2 > "$H/fake-curl/asset.delay"
initialize 4 > "$H/in"
slack_spawn "$H" "$COPY" "" CHE_SLACK_MCP_INSTALL_WAIT=20; W=$!
PART="$(slack_stage "$H")/CheSlackMCP.$SLACK_DESIRED.part"
if wait_until 15 test -s "$PART"; then pass "part of the asset has arrived"; else fail "no partial file at $PART"; fi
# The download is the leader of its own session, so its group is it and curl.
FETCH=$(pgrep -f "download\\.sh fetch .* $H/bin( |\$)" | head -1)
if [ -n "$FETCH" ]; then kill -KILL -- "-$FETCH"; pass "the download was killed"; else fail "no download process found"; fi
kill -KILL "$W" 2>/dev/null; wait "$W" 2>/dev/null
rm -f "$H/fake-curl/asset.delay" "$H/fake-curl/asset.cuts" "$H/started" "$H/out"
if [ ! -e "$H/bin/CheSlackMCP" ]; then pass "nothing was installed"; else fail "something was installed"; fi
slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 0 "$RC" "$H"
check_installed "$H" "$ASSET"
check_started "$H" "$GOOD"
check_clean "$H"

# spectra-scenario: slack-plugin-install / Two starts at once / two starts and one download
test_case "two starts at once install one complete binary"
H="$SCRATCH/race"; slack_home "$H" none; slack_serve "$H" "$ASSET"; echo 2 > "$H/fake-curl/asset.delay"
initialize 5 > "$H/in"
slack_spawn "$H" "$COPY" .1 "$LONG_WAIT"; W1=$!
slack_spawn "$H" "$COPY" .2 "$LONG_WAIT"; W2=$!
wait "$W1"; RC1=$?; wait "$W2"; RC2=$?
if [ "$RC1" = 0 ] && [ "$RC2" = 0 ]; then pass "both starts exit 0"; else fail "exit statuses $RC1 and $RC2: $(head -c 300 "$H/err.1") | $(head -c 300 "$H/err.2")"; fi
if [ "$(grep -c . "$H/started" 2>/dev/null)" = 2 ] && [ "$(grep -cx "$GOOD" "$H/started")" = 2 ]; then pass "both ran the complete asset"; else fail "ran: $(tr '\n' ' ' < "$H/started" 2>/dev/null)"; fi
if [ "$(urls "$H" | grep -c .)" = 1 ]; then pass "the asset was asked for once"; else fail "asked for: $(urls "$H" | tr '\n' ' ')"; fi
check_installed "$H" "$ASSET"
check_clean "$H"

test_case "a download that is already running is not started twice"
H="$SCRATCH/held"; slack_home "$H" none; slack_serve "$H" "$ASSET"
mkdir -m 700 "$(slack_stage "$H")"
HOLDER=$(hold_lock "$(slack_stage "$H")/CheSlackMCP.lock")
wait_until 5 test -e "$(slack_stage "$H")/CheSlackMCP.lock" || fail "the lock is not held"
initialize 11 > "$H/in"
slack_run "$H" "$COPY" "" CHE_SLACK_MCP_INSTALL_WAIT=1; RC=$?
check_status 1 "$RC" "$H"
check_error "$H" 11
check_reason "$H" "in the background"
check_no_network "$H"
kill "$HOLDER"
wait_until 5 bash -c "! kill -0 $HOLDER 2>/dev/null"
slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 0 "$RC" "$H"
check_installed "$H" "$ASSET"

test_case "a move that fails writes no version record"
H="$SCRATCH/mv-fails"; slack_home "$H" none; slack_serve "$H" "$ASSET"
printf '#!/bin/bash\necho "$*" >> "$HOME/mv.calls"\nexit 1\n' > "$H/fakebin/mv"; chmod +x "$H/fakebin/mv"
initialize 6 > "$H/in"
slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
check_status 1 "$RC" "$H"
if [ -s "$H/mv.calls" ]; then pass "the move was reached"; else fail "mv was never called"; fi
check_error "$H" 6
check_nothing_installed "$H"
check_clean "$H"
# A real failure: renaming onto an immutable binary (EPERM).
H="$SCRATCH/mv-immutable"; slack_home "$H" installed 0.0.1; slack_serve "$H" "$ASSET"
chflags uchg "$H/bin/CheSlackMCP"
initialize 7 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
wait_no_fetch "$H" || fail "the download is still running"
chflags nouchg "$H/bin/CheSlackMCP"
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
if [ -s "$H/curl.calls" ]; then pass "the asset was downloaded"; else fail "nothing was downloaded"; fi
if cmp -s "$H/bin/CheSlackMCP" "$INSTALLED"; then pass "the installed binary is kept"; else fail "the binary was replaced"; fi
if [ "$(record_of "$H")" = 0.0.1 ]; then pass "its record is unchanged"; else fail "record: $(record_of "$H")"; fi
check_clean "$H"

# leftovers <home> <age>: what a killed start of an earlier wrapper leaves.
leftovers() {
    mkdir "$1/bin/.CheSlackMCP.lock"; echo 999999 > "$1/bin/.CheSlackMCP.lock/pid"
    ( umask 077; echo partial > "$1/bin/CheSlackMCP.Ab12Cd" )
    age "$2" "$1/bin/.CheSlackMCP.lock/pid" "$1/bin/.CheSlackMCP.lock" "$1/bin/CheSlackMCP.Ab12Cd"
}
# spectra-scenario: slack-plugin-install / Old and recent leftovers / two hours old, one minute old, and a user's own file
test_case "old leftovers of earlier wrappers are removed"
H="$SCRATCH/old"; slack_home "$H"; leftovers "$H" 7200
mkdir "$H/bin/.CheSlackMCP.lock.stale.4242"; age 7200 "$H/bin/.CheSlackMCP.lock.stale.4242"
initialize 8 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
check_clean "$H"

test_case "recent leftovers and other files are kept, and an earlier wrapper's lock is not waited for"
H="$SCRATCH/recent"; slack_home "$H" none; slack_serve "$H" "$ASSET"; leftovers "$H" 60
echo mine > "$H/bin/CheSlackMCP.backup"; chmod 755 "$H/bin/CheSlackMCP.backup"
( umask 077; echo mine > "$H/bin/CheSlackMCP.longer1"; echo mine > "$H/target" )
ln -s "$H/target" "$H/bin/CheSlackMCP.link12"
mkdir "$H/dir"; echo keep > "$H/dir/pid"; ln -s "$H/dir" "$H/bin/.CheSlackMCP.lock.stale.1"
mkdir "$H/bin/.CheSlackMCP.lock.stale.2"; echo x > "$H/bin/.CheSlackMCP.lock.stale.2/other"
age 7200 "$H/bin/CheSlackMCP.backup" "$H/bin/CheSlackMCP.longer1" "$H/target" "$H/bin/CheSlackMCP.link12" \
    "$H/dir" "$H/bin/.CheSlackMCP.lock.stale.1" "$H/bin/.CheSlackMCP.lock.stale.2"
initialize 9 > "$H/in"; T0=$(now)
slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?; T=$(since "$T0")
check_status 0 "$RC" "$H"
if within "$T" 10; then pass "started after ${T} s, without waiting for the lock"; else fail "took ${T} s"; fi
check_started "$H" "$GOOD"
check_installed "$H" "$ASSET"
for f in bin/.CheSlackMCP.lock/pid bin/CheSlackMCP.Ab12Cd bin/CheSlackMCP.backup bin/CheSlackMCP.link12 \
    bin/CheSlackMCP.longer1 target dir/pid bin/.CheSlackMCP.lock.stale.2/other; do
    if [ -e "$H/$f" ]; then pass "$f is kept"; else fail "$f was removed"; fi
done

# spectra-scenario: slack-plugin-install / An installation made by an earlier wrapper / a record written by plugin 0.1.1
test_case "the version record earlier wrappers wrote is accepted"
H="$SCRATCH/record"; slack_home "$H"      # writes the record with echo, as they did
initialize 10 > "$H/in"
slack_run "$H" "$SLACK_WRAPPER" ""; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
check_no_network "$H"
if [ ! -e "$(slack_stage "$H")" ]; then pass "no staging directory was made"; else fail "a staging directory was made"; fi

check_blames_bin() {   # <home> <file with the reason>
    if grep -qF 'it cannot write to ~/bin' "$2"; then pass "the reason is ~/bin"; else fail "~/bin is not named as the reason: $(head -c 400 "$2")"; fi
    if grep -qE 'rm -rf|staging directory' "$1/out" "$1/err"; then fail "the staging directory is blamed"; else pass "the staging directory is not blamed"; fi
}
# spectra-scenario: slack-plugin-install / ~/bin cannot be written and nothing is installed / read-only, a file, or impossible to create
for kind in read-only read-only-staged file missing; do
    test_case "nothing installed and ~/bin cannot be written ($kind)"
    H="$SCRATCH/bin-$kind"; slack_home "$H" none; slack_serve "$H" "$ASSET"
    initialize 12 > "$H/in"; : > "$H/out"; : > "$H/err"
    case "$kind" in
        read-only) chmod 555 "$H/bin" ;;
        read-only-staged) mkdir -m 700 "$(slack_stage "$H")"; chmod 555 "$H/bin" ;;
        file) rmdir "$H/bin"; echo mine > "$H/bin" ;;
        missing) rmdir "$H/bin"; chmod 555 "$H" ;;
    esac
    slack_run "$H" "$COPY" "" "$LONG_WAIT"; RC=$?
    chmod 755 "$H" "$H/bin" 2>/dev/null
    check_status 1 "$RC" "$H"
    check_error "$H" 12
    check_blames_bin "$H" "$H/out"
    check_no_network "$H"
done

# spectra-scenario: slack-plugin-install / ~/bin cannot be written and an older binary is installed / version 0.0.1 in a read-only ~/bin
test_case "an older binary in a ~/bin that cannot be written"
H="$SCRATCH/bin-older"; slack_home "$H" installed 0.0.1; slack_serve "$H" "$ASSET"; chmod 555 "$H/bin"
initialize 13 > "$H/in"
slack_run "$H" "$COPY" ""; RC=$?
chmod 755 "$H/bin"
check_status 0 "$RC" "$H"
check_started "$H" "$(sha "$INSTALLED")"
check_blames_bin "$H" "$H/err"
check_no_network "$H"

# spectra-scenario: slack-plugin-install / The locale does not sort as ASCII / a 5-second download under en_US.ISO8859-1
test_case "CHE_SLACK_MCP_INSTALL_WAIT is read under en_US.ISO8859-1"
H="$SCRATCH/locale"; slack_home "$H" none; slack_serve "$H" "$ASSET"; echo 5 > "$H/fake-curl/asset.delay"
if [ "$(LC_ALL=en_US.ISO8859-1 locale charmap 2>/dev/null)" = ISO8859-1 ]; then pass "the locale is installed"; else fail "en_US.ISO8859-1 is not installed, so this case shows nothing"; fi
initialize 14 > "$H/in"
slack_run "$H" "$COPY" "" "$LONG_WAIT" LC_ALL=en_US.ISO8859-1; RC=$?
check_status 0 "$RC" "$H"
check_started "$H" "$GOOD"
wait_no_fetch "$H" $((SLOW + 15)) || fail "the download is still running"

if ls "$SCRATCH"/*/security.calls >/dev/null 2>&1; then fail "a case called security"; fi
finish_tests
