"""Run a real, offline MCP round trip. Native file access is opt-in."""
import argparse
from contextlib import contextmanager
import json
from pathlib import Path
import select
import subprocess


@contextmanager
def client(exe, version, *, native=False, exports=None, background=None):
    assert sum((bool(native), exports is not None, background is not None)) <= 1
    command = [exe, "--native"] if native else [exe]
    if exports is not None:
        command.append("--exports")
        if exports:
            command.append(str(exports))
    if background is not None:
        command.append("--background")
        if background:
            command.append(str(background))
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, bufsize=0) as process:
        def request(method, params, seq=None):
            message = {"jsonrpc": "2.0", "method": method, "params": params}
            if seq is not None:
                message["id"] = seq
            process.stdin.write(json.dumps(message).encode() + b"\n")
            if seq is None:
                return
            if not select.select([process.stdout], [], [], 8)[0]:
                raise TimeoutError(method)
            reply = json.loads(process.stdout.readline())
            assert reply["jsonrpc"] == "2.0" and reply["id"] == seq
            return reply

        try:
            init = request("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                          "clientInfo": {"name": "line-smoke", "version": "1"}}, 1)
            info = init["result"]["serverInfo"]
            assert info["name"] + " " + info["version"] == version
            request("notifications/initialized", {})
            tools = request("tools/list", {}, 2)["result"]["tools"]
            yield request, tools
            process.stdin.close()
            assert process.wait(timeout=8) == 0
            assert not process.stdout.read() and not process.stderr.read()
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    if not __debug__:
        parser.error("Run without Python optimization flags")
    parser.add_argument("binary", type=Path)
    parser.add_argument("--check-local", action="store_true",
                        help="Compare aggregate native file-header diagnostics with --check")
    args = parser.parse_args()
    exe = str(args.binary.resolve(strict=True))
    version = subprocess.check_output([exe, "--version"], timeout=8, text=True).strip()
    assert version.startswith("che-line-mcp ")
    invalid = subprocess.run([exe, "--NOT-A-SECRET"], capture_output=True, timeout=8)
    assert invalid.returncode == 2 and not invalid.stdout and b"NOT-A-SECRET" not in invalid.stderr

    with client(exe, version) as (request, tools):
        assert [t["name"] for t in tools] == ["get_local_status"]
        assert tools[0]["annotations"]["readOnlyHint"] is True
        assert tools[0]["annotations"]["openWorldHint"] is False
        assert tools[0]["inputSchema"]["additionalProperties"] is False

        denied = request("tools/call", {"name": "get_local_status",
                                         "arguments": {"path": "/DO-NOT-ECHO"}}, 3)["result"]
        assert denied["isError"] and "DO-NOT-ECHO" not in json.dumps(denied)
        assert denied["structuredContent"]["reason"] == "invalid_arguments"
        unknown = request("tools/call", {"name": "get_chats", "arguments": {}}, 4)
        assert unknown["error"]["code"] == -32602
        assert request("tools/list", {}, 5)["result"]["tools"] == tools
        if args.check_local:
            check = json.loads(subprocess.check_output([exe, "--check"], timeout=8))
            status = request("tools/call", {"name": "get_local_status", "arguments": {}}, 6)["result"]
            assert not status["isError"]
            assert check == status["structuredContent"] == json.loads(status["content"][0]["text"])
            assert check["access_path"] == "path0" and not check["can_read_messages"]
            assert check["reader_status"] == "not_configured"
            assert check["line_state"] in ("running", "closed", "unknown")
            expected = {"access_path", "source", "sync_state", "line_state", "reason",
                        "reader_status", "can_read_messages"}
            if check["line_state"] != "closed":
                assert check["reason"] in ("line_running", "line_state_unknown", "line_state_changed")
            else:
                expected.update({"primary_count", "auxiliary_count", "sqlite_headers", "unknown_headers",
                                 "unsafe_files", "short_headers", "unreadable_files"})
            assert check["sync_state"] == "unknown"
            assert set(check) == expected
    print("PASS", version, "stdio, tool list, invalid requests, EOF",
          "and local status" if args.check_local else "(no native probe)")


if __name__ == "__main__":
    main()
