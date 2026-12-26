#!/bin/bash
# Self-test for tests/lib/pty_run.py, which runs calibrate under a
# pseudo-terminal in test-config-validation.sh (PsychQuant/che-msg#52).
#
# A helper that hangs, or that exits 1 with no output file, would make those
# cases fail for a reason they do not name, or pass on a stale log. The
# timeout cases come from the #52 verify: once a child had closed its copies
# of the terminal, the wait had no deadline; and on a timeout the terminal was
# closed before the kill, so the child died of SIGHUP first and killpg raised
# (6 runs in 10 with a bash child: a traceback, exit 1, no output file).
# A command that ends before its input is written made the write fail with
# EIO on macOS under load: a traceback and exit 1 (#178).
#
# Only stand-in commands run here (bash, sleep); nothing touches LINE or the
# mouse.
#
# Usage:
#   bash tests/che-archive-lines/test-pty-run.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PTY_RUN="$(cd "$SCRIPT_DIR/../lib" && pwd)/pty_run.py"
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/archive-lines-pty-XXXXXX") || { echo "✗ mktemp failed" >&2; exit 1; }
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || { echo "✗ scratch dir missing" >&2; exit 1; }
trap 'rm -rf "$SCRATCH"' EXIT
export PYTHONDONTWRITEBYTECODE=1

PASSED=0
FAILED=0
OUT="$SCRATCH/out.log"
ERR="$SCRATCH/err.log"
ok()  { echo "  ✓ $1"; PASSED=$((PASSED + 1)); }
bad() { echo "  ✗ $1"; sed 's/^/      out: /' "$OUT" 2>/dev/null; sed 's/^/      err: /' "$ERR"; FAILED=$((FAILED + 1)); }
pty() {  # $@ = pty_run.py arguments after its own name, OUT excluded
    rm -f "$OUT"
    python3 "$PTY_RUN" "$@" 2> "$ERR"
}
pty_out() { pty "$OUT" "$@"; }                                 # INPUT CMD [ARG...]
pty_out_t() { local t="$1"; shift; pty --timeout "$t" "$OUT" "$@"; }  # SECONDS INPUT CMD [ARG...]
gone() { ! kill -0 "$(cat "$1")" 2>/dev/null; }

echo "test-pty-run.sh (#52)"

# ---- what the calibrate cases rely on ----
pty_out $'\n250\n' /bin/bash -c '[ -t 0 ] && [ -t 1 ] && [ -t 2 ] || exit 3; read -r a || exit 4; read -r b || exit 5; [ -z "$a" ] && [ "$b" = 250 ] || exit 6; read -r c && exit 7; exit 0'
rc=$?
if [ "$rc" -eq 0 ]; then ok "stdin, stdout and stderr are a terminal; the lines arrive in order, then end of input"
else bad "terminal and line order (exit $rc)"; fi
pty_out '' /bin/bash -c 'read -r a && exit 3; echo "first read: end of input"; exit 0'
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'first read: end of input' "$OUT"; then ok "empty input: the first read sees end of input; output reaches OUT"
else bad "empty input (exit $rc)"; fi
pty_out '' /bin/bash -c 'exit 7'
rc=$?
if [ "$rc" -eq 7 ]; then ok "the command's exit status is passed through"
else bad "exit status (exit $rc)"; fi
pty_out '' /bin/bash -c 'kill -TERM $$'
rc=$?
if [ "$rc" -eq 143 ]; then ok "a command ended by SIGTERM gives 128 + 15"
else bad "signal exit (exit $rc)"; fi
# #178: the command can end before its input is written. Then no process has
# the terminal open, and on macOS the write gets EIO (seen under load with the
# SIGTERM case above). Linux keeps the write in the terminal's buffer instead,
# so this runs pty_run.py in-process with os.write replaced: it waits until the
# command has exited, then raises EIO the way macOS does. Same on every run.
# It asks ps, so that the exit status is still uncollected, as in the real case.
# These commands print nothing, and output is not checked: when a command exits,
# macOS can drop what nobody has read (https://bugs.ruby-lang.org/issues/20682).
pty_eio() {  # $@ = [--timeout SECONDS] INPUT CMD [ARG...]
    local options=()
    if [ "$1" = --timeout ]; then options=("$1" "$2"); shift 2; fi
    rm -f "$OUT"
    python3 - "$(dirname "$PTY_RUN")" ${options[@]+"${options[@]}"} "$OUT" "$@" 2> "$ERR" <<'PY'
import errno, os, subprocess, sys, time
sys.path.insert(0, sys.argv[1])
import pty_run

late = float(os.environ.get("LATE", "0"))  # how long the write is held up after that

started = []
real_popen = subprocess.Popen
def popen(*args, **kwargs):
    proc = real_popen(*args, **kwargs)
    started.append(proc)
    return proc
def write_after_exit(fd, data):
    pid = str(started[0].pid)  # the command; every ps below is started too
    give_up = time.monotonic() + pty_run.TIMEOUT
    while not subprocess.run(["ps", "-o", "stat=", "-p", pid],
                             stdout=subprocess.PIPE).stdout.strip().startswith(b"Z"):
        assert time.monotonic() < give_up, "the command is still running"
        time.sleep(0.01)
    time.sleep(late)
    raise OSError(errno.EIO, os.strerror(errno.EIO))
subprocess.Popen = popen
os.write = write_after_exit
sys.exit(pty_run.main(["pty_run.py"] + sys.argv[2:]))
PY
}
pty_eio '' /bin/bash -c 'kill -TERM $$'
rc=$?
if [ "$rc" -eq 143 ] && [ -f "$OUT" ] && [ ! -s "$ERR" ]; then ok "the command exits before its input is written (EIO): 128 + 15, OUT written, nothing on stderr"
else bad "exit before the input is written, signal (exit $rc)"; fi
pty_eio $'250\n' /bin/bash -c 'exit 7'
rc=$?
if [ "$rc" -eq 7 ] && [ -f "$OUT" ] && [ ! -s "$ERR" ]; then ok "the command exits before its input is written (EIO): its exit status is passed through, OUT written, nothing on stderr"
else bad "exit before the input is written, status (exit $rc)"; fi
# On a machine this busy the write can also come after the deadline. The command
# ended in time, so it is not reported as still running.
LATE=0.4 pty_eio --timeout 0.3 $'250\n' /bin/bash -c 'exit 7'
rc=$?
if [ "$rc" -eq 7 ] && [ -f "$OUT" ] && ! grep -q 'still running' "$OUT" && [ ! -s "$ERR" ]; then ok "the same, with the write held up past the deadline: the exit status, not a timeout"
else bad "exit before the input is written, late (exit $rc)"; fi
# A background process that keeps the terminal open is a timeout, although the
# command itself has ended.
python3 "$PTY_RUN" --timeout 1 "$OUT" '' /bin/bash -c 'sleep 30 & exit 0' 2> "$ERR"
rc=$?
if [ "$rc" -eq 124 ] && grep -q 'still running' "$OUT"; then ok "the command ends but a background process holds the terminal: 124, and OUT says killed"
else bad "a background process holds the terminal (exit $rc)"; fi
pty_out 'no newline' /bin/bash -c 'exit 0'
rc=$?
if [ "$rc" -eq 2 ] && grep -q 'must be empty or end with a newline' "$OUT"; then ok "input that does not end in a newline: exit 2, and OUT says why"
else bad "bad input (exit $rc)"; fi

# ---- timeout: 124 within the deadline, OUT written, the child killed ----
# The child keeps the terminal open. Repeated, because the SIGHUP race lost
# only some of the time.
for i in 1 2 3 4 5; do
    start=$SECONDS
    pty_out_t 0.5 '' /bin/bash -c 'echo $$ > "$1"; sleep 30' _ "$SCRATCH/child.pid"
    rc=$?; took=$((SECONDS - start))
    if [ "$rc" -eq 124 ] && [ "$took" -lt 10 ] && grep -q 'killed' "$OUT" && [ ! -s "$ERR" ] && gone "$SCRATCH/child.pid"; then ok "timeout, child holds the terminal (run $i): 124 in ${took}s, OUT says killed, nothing on stderr"
    else bad "timeout, child holds the terminal (run $i) (exit $rc, ${took}s)"; fi
done
# The child closes its copies of the terminal and keeps running: the terminal
# reaches end of file at once, and only the wait can enforce the deadline.
start=$SECONDS
pty_out_t 1 '' /bin/bash -c 'exec </dev/null >/dev/null 2>&1; sleep 30 & echo $! > "$1"; wait' _ "$SCRATCH/sleep.pid"
rc=$?; took=$((SECONDS - start))
if [ "$rc" -eq 124 ] && [ "$took" -lt 10 ] && grep -q 'killed' "$OUT" && [ ! -s "$ERR" ] && gone "$SCRATCH/sleep.pid"; then ok "timeout after the child closed the terminal: 124 in ${took}s, its process group killed"
else bad "timeout after the child closed the terminal (exit $rc, ${took}s)"; fi
for t in 0 -1 abc; do
    pty_out_t "$t" '' /bin/bash -c 'exit 0'
    rc=$?
    if [ "$rc" -eq 2 ] && grep -q -- '--timeout' "$OUT"; then ok "--timeout $t is refused with exit 2"
    else bad "--timeout $t (exit $rc)"; fi
done

echo
echo "Results: $PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
