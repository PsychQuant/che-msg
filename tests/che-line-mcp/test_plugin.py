"""Offline marketplace / stdio test. No UI, message query or authorization."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "che-line-mcp/Tools"))
from check_stdio import client


# spectra-scenario: line-ax-export / Discover tools through the plugin
def verify():
    content = json.loads((root / ".claude-plugin/marketplace.json").read_text())
    plugins = [item for item in content["plugins"] if item["name"] == "che-line-mcp"]
    assert content["name"] == "che-msg" and len(plugins) == 1
    plugin = root / plugins[0]["source"]
    manifest = json.loads((plugin / ".claude-plugin/plugin.json").read_text())
    assert all(manifest[key] == plugins[0][key] for key in ["name", "version", "description"])
    server = json.loads((plugin / ".mcp.json").read_text())["line"]
    assert server["type"] == "stdio" and not server.get("args")
    wrapper = Path(server["command"].replace("${CLAUDE_PLUGIN_ROOT}", str(plugin)))
    assert wrapper == plugin / "bin/che-line-mcp-wrapper.sh" and os.access(wrapper, os.X_OK)
    binary = root / "che-line-mcp/.build/release/CheLineMCP"
    version = subprocess.check_output([binary, "--version"], text=True, timeout=10).strip()
    assert version == manifest["name"] + " " + manifest["version"]

    def check_tools(path):
        with client(str(path), version) as (_, tools):
            assert {t["name"] for t in tools} == {
                "get_chats", "get_chat", "search_chats", "get_chat_history",
                "search_messages", "search_chat_list", "download_chat_history"}
            assert all(t["annotations"]["readOnlyHint"] == (t["name"] != "download_chat_history") for t in tools)
            download = next(t for t in tools if t["name"] == "download_chat_history")
            assert set(download["inputSchema"]["properties"]) == {"chat_title"}

    check_tools(wrapper)
    with tempfile.TemporaryDirectory(prefix="line plugin ", dir="/private/tmp") as directory:
        cached = Path(directory) / "cache" / "che-line-mcp"
        shutil.copytree(plugin, cached, ignore=shutil.ignore_patterns("server"))
        launcher = cached / "bin" / wrapper.name
        clean = {"HOME": directory, "PATH": "/usr/bin:/bin"}
        missing = subprocess.run([launcher], input=b"", capture_output=True, env=clean, timeout=8)
        assert missing.returncode != 0 and not missing.stdout and b"CheLineMCP" in missing.stderr
        denied = subprocess.run([wrapper, "--setup"], input=b"", capture_output=True, env=clean, timeout=8)
        assert denied.returncode != 0 and not denied.stdout
        (cached / "server").mkdir()
        shutil.copy2(binary, cached / "server/CheLineMCP")
        check_tools(launcher)
    if len(sys.argv) == 2:
        archive = Path(sys.argv[1]).resolve(strict=True)
        with zipfile.ZipFile(archive) as zipped:
            assert set(zipped.namelist()) == {
                "che-line-mcp/.mcp.json", "che-line-mcp/.claude-plugin/plugin.json", "che-line-mcp/README.md",
                "che-line-mcp/bin/che-line-mcp-wrapper.sh", "che-line-mcp/server/CheLineMCP", "che-line-mcp/LICENSE"}
        with tempfile.TemporaryDirectory(prefix="unpacked plugin ", dir="/private/tmp") as dest:
            subprocess.run(["/usr/bin/unzip", "-q", str(archive), "-d", dest], check=True)
            check_tools(Path(dest)/"che-line-mcp"/"bin"/wrapper.name)
    print("PASS che-msg marketplace, local and packaged LINE plugin, seven MCP tools")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without Python optimization")
    verify()
