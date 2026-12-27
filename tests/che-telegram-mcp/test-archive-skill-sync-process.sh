#!/bin/bash
# What /archive-telegram does while the resident sync process holds TDLib (PsychQuant/che-msg#62).
#
# Reads the text of SKILL.md only: it cannot show what Claude does with it. The answers of the tools
# the text relies on are tested in che-telegram-all-mcp (SyncProcessRoutingTests for auth_status,
# SyncProcessArchiveToolTests for the archive).
#
# Usage:
#   bash tests/che-telegram-mcp/test-archive-skill-sync-process.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
SKILL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/plugins/che-telegram-mcp/skills/archive-telegram/SKILL.md"
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# $1 = heading the section starts with, $2 = what it has to say, $3... = strings one line of it has to hold
says() {
    local section=$1 what=$2 lines
    shift 2
    lines=$(awk -v s="## ${section}" '/^## /{on = index($0, s) == 1} on' "$SKILL")
    for part in "$@"; do lines=$(printf '%s\n' "$lines" | grep -F -- "$part"); done
    [ -n "$lines" ] && pass "SKILL.md $section $what" || fail "SKILL.md $section does not say: $what"
}
says "Step 3" "goes on when the sync process runs and is logged in" '`sync_process`' '`state` 是 `ready`' '`running` 是 true' '繼續' '0.11.0 之後'
says "Step 3" "stops otherwise and passes next_step on" '`sync_process`' '停止' '`next_step`'
says "Step 3" "still stops for every other holder" '`tdlib_in_use`' '停止'
says "Step 4" "archives no further chats in two cases" '兩種情形' '不再歸檔剩下的聊天'
says "Step 4" "names the first: a chat came from the cache unasked" '- manifest' '`source` 是 `local-cache`' '使用者沒有要求'
# spectra-scenario: telegram-chat-archive / An unasked cache archive during a run / with and without the line of the sync process
says "Step 4" "stops also without the line of the sync process" '- manifest' 'The sync process did not run this' '沒有這一行也一樣要停'
says "Step 4" "says that no download was tried" '- manifest' '沒有嘗試下載媒體'
says "Step 6" "keeps the pending media after a cache archive" '`pending_media`' '`local-cache`' '保持原值' '不要換成空的清單'
says "Step 4" "names the second: the sync process is gone" '- 錯誤' '`sync_process_unavailable`' '連線就斷了'
says "Step 7" "reports why the sync process did not run it" '`local-cache`' '同步程序沒有接手'
says "Step 7" "names the error without an answer" '`sync_process_unavailable`' '安全'
says "注意" "leaves installing and removing the sync process to the user" 'telegram-all sync install' 'telegram-all sync uninstall' '不要自己' 'telegram-all sync status'

echo
if [ "$FAIL" -gt 0 ]; then echo "$FAIL check(s) failed"; exit 1; fi
echo "all checks passed"
