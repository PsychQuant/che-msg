"""Offline marketplace / stdio test with the built CheLineMCP. No UI, message
query, authorization or download: every start has a HOME of its own, and the
one start without a binary runs a wrapper that pins no sha256."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from unittest import mock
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
    desired = re.findall(r'^DESIRED_VERSION="([0-9]+\.[0-9]+\.[0-9]+)"$', wrapper.read_text(), re.M)
    assert [version] == ["che-line-mcp " + item for item in desired], (version, desired)

    def check_tools(path):
        # The user's own ~/bin/CheLineMCP is neither started nor updated.
        with tempfile.TemporaryDirectory(prefix="line home ", dir="/private/tmp") as home, \
                mock.patch.dict(os.environ, {"HOME": home}), \
                client(str(path), version) as (_, tools):
            assert {t["name"] for t in tools} == {
                "get_chats", "get_chat", "search_chats", "get_chat_history",
                "search_messages", "search_chat_list", "download_chat_history"}
            assert all(t["annotations"]["readOnlyHint"] == (t["name"] != "download_chat_history") for t in tools)
            download = next(t for t in tools if t["name"] == "download_chat_history")
            assert set(download["inputSchema"]["properties"]) == {"chat_title"}

    # HOME/bin is empty, so this is the build of this checkout.
    check_tools(wrapper)
    with tempfile.TemporaryDirectory(prefix="line plugin ", dir="/private/tmp") as directory:
        cached = Path(directory) / "cache" / "che-line-mcp"
        shutil.copytree(plugin, cached, ignore=shutil.ignore_patterns("server"))
        launcher = cached / "bin" / wrapper.name
        clean = {"HOME": directory, "PATH": "/usr/bin:/bin"}
        launcher.write_text(re.sub(r'^(SHA256_PIN(?:_VERSION)?)=.*$', r'\1=""', launcher.read_text(), flags=re.M))
        first = b'{"jsonrpc":"2.0","id":7,"method":"initialize","params":{}}\n'
        missing = subprocess.run([launcher], input=first, capture_output=True, env=clean, timeout=20)
        reply = json.loads(missing.stdout)
        assert missing.returncode == 1 and b"CheLineMCP" in missing.stderr
        assert reply["id"] == 7 and "has no sha256" in reply["error"]["message"]
        assert not (Path(directory) / "bin").exists()
        denied = subprocess.run([wrapper, "--setup"], input=b"", capture_output=True, env=clean, timeout=8)
        assert denied.returncode == 64 and not denied.stdout and b"--setup" in denied.stderr
        (cached / "server").mkdir()
        shutil.copy2(binary, cached / "server/CheLineMCP")
        check_tools(launcher)
    if len(sys.argv) == 2:
        archive = Path(sys.argv[1]).resolve(strict=True)
    else:
        packaged = subprocess.run([sys.executable, "-B", root / "che-line-mcp/Tools/package_plugin.py"],
                                  capture_output=True, text=True, timeout=60)
        assert packaged.returncode == 0, packaged.stderr
        archive = root / "che-line-mcp/.build" / packaged.stdout.strip()
        assert archive.name.startswith("che-line-mcp-" + manifest["version"] + "-macos-")
    with zipfile.ZipFile(archive) as zipped:
        assert sorted(zipped.namelist()) == sorted("che-line-mcp/" + name for name in [
            ".mcp.json", ".claude-plugin/plugin.json", "README.md", "CHANGELOG.md", "LICENSE",
            "bin/che-line-mcp-wrapper.sh", "lib/download.sh", "lib/startup-error.sh", "server/CheLineMCP"])
    with tempfile.TemporaryDirectory(prefix="unpacked plugin ", dir="/private/tmp") as dest:
        subprocess.run(["/usr/bin/unzip", "-q", str(archive), "-d", dest], check=True)
        check_tools(Path(dest)/"che-line-mcp"/"bin"/wrapper.name)
    print("PASS che-msg marketplace, local and packaged LINE plugin, seven MCP tools")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without Python optimization")
    verify()
