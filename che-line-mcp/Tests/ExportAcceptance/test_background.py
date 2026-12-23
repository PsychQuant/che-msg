"""Offline checks of the isolated, read-only LINE background executable."""
import subprocess
from pathlib import Path
import tempfile
import sys

# spectra-scenario: line-background-export / No UI control dependency
# spectra-scenario: line-background-export / No UI control dependency / No simulated events
def verify(binary):
    exe = Path(binary).resolve(strict=True)
    symbols = subprocess.check_output(["/usr/bin/nm", "-u", exe], text=True, timeout=15)
    assert "_AXUIElementCopyAttributeValue" in symbols
    for disallowed in ["AXUIElementPerformAction", "AXUIElementSetAttributeValue",
                       "AXUIElementPostKeyboardEvent", "CGEventPostToPid", "CGEventPost",
                       "CGEventCreateKeyboardEvent", "CGEventCreateMouseEvent",
                       "CGWarpMouseCursorPosition", "CGPostMouseEvent", "CGDisplayMoveCursorToPoint",
                       "CGWindowListCreateImage", "NSPasteboard", "NSAppleScript", "SCStream"]:
        assert disallowed not in symbols, disallowed
    for args in [[], ["save"], ["inspect", "--click"], ["inspect", "--output", "/DO-NOT-LOG"]]:
        p = subprocess.run([exe, *args], capture_output=True, timeout=6)
        assert p.returncode == 2 and not p.stdout and b"DO-NOT-LOG" not in p.stderr
    print("PASS: read-only AX imports, no simulated input, screenshots or clipboard, invalid commands rejected")


def verify_server(binary):
    sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Tools"))
    from check_stdio import client
    exe = str(Path(binary).resolve(strict=True))
    version = subprocess.check_output([exe, "--version"], text=True, timeout=6).strip()
    for bad in (["--background", "--native"], ["--background", "relative.txt"]):
        p = subprocess.run([exe, *bad], input=b"", capture_output=True, timeout=5)
        assert p.returncode == 2 and not p.stdout
    with tempfile.TemporaryDirectory(dir="/private/tmp") as directory:
        file = Path(directory) / "selected.txt"
        content = "2026.12.14 星期一\n08:00 合成資料\n"
        file.write_text(content, encoding="utf-8")
        with client(exe, version, background=file) as (request, tools):
            assert {tool["name"] for tool in tools} == {
                "get_chats", "get_chat", "get_chat_history", "search_chats", "search_messages"}
            assert all(t["annotations"]["readOnlyHint"] for t in tools)
            listing = request("tools/call", {"name":"get_chats", "arguments":{}}, 3)["result"]["structuredContent"]
            assert listing["source"] == "line-background" and listing["partial"]
            chat_id = listing["items"][0]["chat_id"]
            args = {"chat_id": chat_id}
            data = request("tools/call", {"name":"get_chat_history", "arguments":args}, 4)["result"]["structuredContent"]
            assert data["items"][0]["text"] == "合成資料" and data["access_path"] == "background-file"
            assert "loaded_messages_only" in data["partial_reasons"]
            denied = request("tools/call", {"name":"get_chats", "arguments":{"path":"DO-NOT-LOG"}}, 5)["result"]
            assert denied["isError"] and denied["structuredContent"]["source"] == "line-background"
            assert "DO-NOT-LOG" not in str(denied)
            assert request("tools/call", {"name":"sync", "arguments":{}}, 6)["error"]["code"] == -32602
        assert file.read_text(encoding="utf-8") == content
    print("PASS: background MCP source and read-only isolation")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without Python optimization")
    verify(sys.argv[1])
    if len(sys.argv) == 3:
        verify_server(sys.argv[2])
