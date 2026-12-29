"""Real stdio protocol against a temporary, synthetic chat only."""
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Tools"))
from check_stdio import client

SAMPLE = """[LINE] 與讀書會的聊天記錄
儲存日期：2026/12/16 08:03

2026/12/14（一）
10:00\t小晴\t今天集合
10:00\t小晴\t今天集合
2026/12/15（二）
09:07\t小明\t晚安
"""
EXPECTED = {"get_chats", "get_chat", "search_chats", "get_chat_history", "search_messages"}


# spectra-scenario: line-ax-export / Discover and query exports
# spectra-scenario: line-ax-export / Discover and query exports / Search by text
def verify(exe):
    version = subprocess.check_output([exe, "--version"], timeout=8, text=True).strip()
    for bad in (["--exports", "--native"], ["--native", "--exports"], ["--exports", "sensitive.txt"],
                ["--exports", "/private/tmp/../sensitive.txt"], ["--exports", "/", "/sensitive.txt"]):
        failure = subprocess.run([exe, *bad], capture_output=True, timeout=5, stdin=subprocess.DEVNULL)
        assert failure.returncode == 2 and not failure.stdout and b"sensitive" not in failure.stderr

    # The server cannot act on any control of LINE, a row of the chat list included.
    # spectra-scenario: line-ax-export / A chat that is not open / No action is possible
    imports = subprocess.check_output(["/usr/bin/nm", "-u", exe], text=True, timeout=10)
    for symbol in ("AXUIElementPerformAction", "AXUIElementSetAttributeValue", "CGEventCreateKeyboardEvent", "CGEventPost", "AXUIElementPostKeyboardEvent",
                   "CGEventCreateMouseEvent", "CGWarpMouseCursorPosition", "CGDisplayMoveCursorToPoint",
                   "NSPasteboard", "CGWindowListCreateImage", "NSAppleScript", "SCStream"):
        assert symbol not in imports, symbol

    # spectra-scenario: line-ax-export / Discover the download action
    # Discovery alone must never interact with LINE or open the default folder.
    with client(exe, version, exports="") as (request, tools):
        assert {t["name"] for t in tools} == EXPECTED | {"download_chat_history", "search_chat_list"}
        action = next(t for t in tools if t["name"] == "download_chat_history")
        assert not action["annotations"]["readOnlyHint"] and not action["annotations"]["idempotentHint"]
        assert not action["annotations"]["destructiveHint"]
        assert "已載入" in action["description"] and "已讀" in action["description"]
        assert "儲存視窗" in action["description"] and "不會自行切換" in action["description"]
        assert not action["inputSchema"]["additionalProperties"]
        assert not action["inputSchema"]["required"]
        assert set(action["inputSchema"]["properties"]) == {"chat_title"}
        assert action["inputSchema"]["properties"]["chat_title"]["type"] == "string"
        assert action["inputSchema"]["properties"]["chat_title"]["maxLength"] == 256
        assert all(t["annotations"]["readOnlyHint"] for t in tools if t != action)
        finder = next(t for t in tools if t["name"] == "search_chat_list")
        assert finder["inputSchema"]["required"] == ["query"]
        assert set(finder["inputSchema"]["properties"]) == {"query", "limit"}
        assert "已讀" in finder["description"] and "名稱" in finder["description"]
        assert all("片段" in t["description"] for t in tools if t not in (action, finder))
    with client(exe, version, exports="--read-only") as (request, tools):
        assert {t["name"] for t in tools} == EXPECTED
        denied = request("tools/call", {"name": "download_chat_history", "arguments": {}}, 3)
        assert denied["error"]["code"] == -32602
    with TemporaryDirectory(dir="/private/tmp", prefix="line-stdio-") as directory:
        folder = Path(directory)
        file = folder / "private-filename.txt"
        file.write_text(SAMPLE, encoding="utf-8")
        with client(exe, version, exports=folder) as (request, tools):
            assert len(tools) == 5 and {t["name"] for t in tools} == EXPECTED
            denied = request("tools/call", {"name": "download_chat_history", "arguments": {}}, 99)
            assert denied["error"]["code"] == -32602
            for t in tools:
                assert t["annotations"]["readOnlyHint"] and not t["annotations"]["openWorldHint"]
                assert not t["inputSchema"]["additionalProperties"]
                assert "匯出" in t["description"]
                assert not {"path", "output_path", "root"} & set(t["inputSchema"]["properties"])

            seq = 2

            def call(name, error=None, **args):
                nonlocal seq
                seq += 1
                response = request("tools/call", {"name": name, "arguments": dict(args)}, seq)["result"]
                assert bool(response.get("isError")) == (error is not None)
                data = response["structuredContent"]
                assert data == json.loads(response["content"][0]["text"])
                assert (data["source"], data["access_path"]) == ("line-export", "export-file")
                assert "private-filename" not in json.dumps(response) and directory not in json.dumps(response)
                if error:
                    assert data["reason"] == error and "DO-NOT-ECHO" not in json.dumps(response)
                else:
                    assert data["sync_state"] == "unknown" and data["attachments_included"] is False
                return data

            chat = call("get_chats")["items"][0]
            assert chat["title"] == "讀書會" and "messages" not in chat
            scope = {"chat_id": chat["chat_id"]}
            assert call("get_chat", **scope)["items"] == [chat]
            assert call("search_chats", query="讀書")["items"] == [chat]
            hits = call("search_messages", query="集合", **scope)
            history = call("get_chat_history", since_date="2026-12-14", until_date="2026-12-14", **scope)
            assert len(hits["items"]) == 2 and hits["items"] == history["items"]
            assert len({row["message_id"] for row in hits["items"]}) == 2
            assert call("search_messages", query="找不到", **scope)["items"] == []
            call("get_chat_history", "invalid_arguments", path="/DO-NOT-ECHO", **scope)
            call("get_chat", "chat_not_found", chat_id="DO-NOT-ECHO")
            first = call("get_chat_history", limit=1, **scope)
            assert first["items"][0]["text"] == "晚安"
            token = first["next_cursor"]
            file.write_text(SAMPLE + "12:15\t小明\t午安\n", encoding="utf-8")
            call("get_chat_history", "source_changed", limit=1, cursor=token, **scope)
            for denied in ("get_local_status", "send_message", "line_capture", "get_contacts", "dump_chat_to_markdown"):
                seq += 1
                assert request("tools/call", {"name": denied, "arguments": {}}, seq)["error"]["code"] == -32602
            # LINE 26.6 on macOS can start with a date and put the sender
            # and message in a single space-delimited field.
            file.write_text("2026.12.14 星期一\n08:00 小 明 集合\n第二行\n"
                            "08:00 小 明 集合\n2026.12.15 星期二\n09:30 系統事件\n", encoding="utf-8")
            mac = call("get_chats")["items"][0]
            assert mac["title"] is None and mac["chat_id"] == scope["chat_id"]
            assert call("get_chat", **scope)["items"] == [mac]
            by_title = call("search_chats", query="讀書會")
            assert not by_title["items"] and "title_unavailable" in by_title["partial_reasons"]
            first = call("get_chat_history", limit=1, **scope)
            second = call("get_chat_history", limit=1, cursor=first["next_cursor"], **scope)
            assert second["items"][0]["text"] == "小 明 集合"
            assert second["items"][0]["sender"]["display_name"] is None
            mac_hits = call("search_messages", query="第二行", **scope)
            assert mac_hits["items"][0]["text"] == "小 明 集合\n第二行"
            assert mac_hits["partial_reasons"] == ["sender_unavailable"]
            assert mac_hits["skipped_count"] == 0
            file.write_text("DO-NOT-ECHO", encoding="utf-8")
            call("get_chats", "unsupported_export")
            file.unlink()
            call("get_chats", "export_missing")
            file.write_text(SAMPLE, encoding="utf-8")
            (folder / "alias.txt").symlink_to(file)
            call("get_chats", "unsafe_export")
        with client(exe, version, exports=file) as (request, _):
            result = request("tools/call", {"name": "get_chats", "arguments": {}}, 3)["result"]
            assert result["structuredContent"]["items"] == [chat]
        assert file.read_text(encoding="utf-8") == SAMPLE
    # Default discovery never changes mode, even after a successful export.
    with client(exe, version) as (_, tools):
        assert [t["name"] for t in tools] == ["get_local_status"]
    print("PASS", version, "optional download, five export queries, pagination, scope, isolation and redaction")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without optimization flags")
    verify(str(Path(sys.argv[1]).resolve(strict=True)))
