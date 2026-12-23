"""Opt-in acceptance for an authorized, synthetic-only native LINE account."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Tools"))
from check_stdio import client


class Blocked(Exception):
    pass


def require_closed():
    result = subprocess.run(["/usr/bin/pgrep", "-x", "LINE"], capture_output=True, timeout=5)
    if result.returncode != 1 or result.stderr:
        raise Blocked("無法確認 LINE 已關閉。程式不會自行關閉 LINE。")


# spectra-scenario: line-path0-reader / Repeat a native lookup
# spectra-scenario: line-path0-reader / Repeat a native lookup / Authorized local test
def verify_native(request, tools):
    names = {t["name"] for t in tools}
    if not {"get_local_status", "get_chat_history", "search_messages"} <= names:
        raise Blocked("這次原生驗證未成功，未開放歷史與搜尋工具。")
    if any(t.get("annotations", {}).get("readOnlyHint") is not True for t in tools):
        raise ValueError("unexpected write tool")
    check = request("tools/call", {"name": "get_local_status", "arguments": {}}, 3)["result"]
    status = check["structuredContent"]
    if check.get("isError") or status.get("can_read_messages") is not True or status.get("line_state") != "closed":
        raise Blocked("無法確認本機訊息來源及 LINE 關閉狀態。")
    account = os.environ.get("CHE_LINE_TEST_ACCOUNT_ID")
    chat = os.environ.get("CHE_LINE_TEST_CHAT_ID")
    if not account or not chat:
        raise Blocked("需指定只含合成訊息的已授權測試帳號和聊天室。")
    marker = "LINE-LOCAL-EXAMPLE-42"
    ids = []
    histories = []
    seq = 4
    for name in ["get_chat_history", "get_chat_history", "search_messages"]:
        args = {"account_id": account, "chat_id": chat, "limit": 50}
        if name == "search_messages":
            args["query"] = marker
        matches, order = [], []
        seen, cursors = set(), set()
        while True:
            require_closed()
            result = request("tools/call", {"name": name, "arguments": dict(args)}, seq)["result"]
            seq += 1
            if result.get("isError"):
                raise Blocked("原生查詢未成功，無法核對訊息。")
            page = result["structuredContent"]
            if (page["account_id"], page["chat_id"], page["access_path"], page["source"]) != (
                account, chat, "path0", "local-cache"
            ):
                raise ValueError("unexpected source")
            if page["partial"] is not False:
                raise Blocked("測試對話資料不完整。")
            for row in page["items"]:
                message_id = row["message_id"]
                if not message_id or message_id in seen or len(seen) >= 100_000:
                    raise ValueError("invalid or repeated row")
                seen.add(message_id)
                if row["text"] == marker:
                    matches.append(message_id)
                if name == "get_chat_history":
                    order.append((message_id, row["sent_at"]))
            cursor = page["next_cursor"]
            if cursor is None:
                break
            if not page["items"] or not isinstance(cursor, str) or not cursor or cursor in cursors:
                raise ValueError("invalid cursor")
            cursors.add(cursor)
            args["cursor"] = cursor
        if len(matches) != 1:
            raise Blocked("每次查詢都必須剛好找到一則合成測試訊息。")
        ids.append(matches[0])
        if name == "get_chat_history":
            histories.append(order)
    require_closed()
    if not (ids[0] == ids[1] == ids[2] and histories[0] == histories[1]):
        raise ValueError("inconsistent native results")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    if not __debug__:
        parser.error("Run without Python optimization flags")
    exe = str(args.binary.resolve(strict=True))
    version = subprocess.check_output([exe, "--version"], timeout=8, text=True).strip()
    if not version.startswith("che-line-mcp "):
        raise ValueError("wrong executable")
    preflight = subprocess.run([exe, "--verify-native"], capture_output=True, timeout=30)
    if preflight.returncode == 3:
        reason = json.loads(preflight.stdout)["reason"]
        if reason not in {"line_running", "line_state_unknown", "line_state_changed", "unsupported_schema",
                          "unrecognized_header", "sqlite_notadb", "sqlite_corrupt",
                          "store_busy", "store_missing", "test_scope_required",
                          "test_marker_missing", "test_marker_ambiguous", "multiple_stores", "incomplete_test"}:
            reason = "source_unavailable"
        raise Blocked(f"原生資料驗證尚未通過（{reason}），未啟動 MCP 對話查詢。")
    preflight.check_returncode()
    with client(exe, version, native=True) as (request, tools):
        verify_native(request, tools)
    print("PASS 原生測試訊息的識別碼與歷史順序一致。")


if __name__ == "__main__":
    try:
        main()
    except Blocked as exc:
        print("BLOCKED", exc, file=sys.stderr)
        sys.exit(3)
    except Exception:
        # Avoid including response content, chat IDs and local paths in logs.
        print("FAIL 原生訊息驗收未通過。", file=sys.stderr)
        sys.exit(1)
