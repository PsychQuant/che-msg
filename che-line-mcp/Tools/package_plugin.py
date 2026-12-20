"""Package only the plugin entry points and the local macOS release build."""
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile

package = Path(__file__).resolve().parents[1]
plugin = package.parent / "plugins" / "che-line-mcp"
binary = package / ".build" / "release" / "CheLineMCP"


def main():
    manifest = json.loads((plugin / ".claude-plugin/plugin.json").read_text())
    name, version = manifest["name"], manifest["version"]
    if name != "che-line-mcp" or not version.replace(".", "").replace("-", "").isalnum():
        raise SystemExit("Invalid plugin version")
    expected = name + " " + version
    if subprocess.check_output([binary, "--version"], text=True, timeout=8).strip() != expected:
        raise SystemExit("Build the matching release before packaging")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", binary], check=True)
    paths = {key: plugin / key for key in (
        ".mcp.json", ".claude-plugin/plugin.json", "README.md", "bin/che-line-mcp-wrapper.sh")}
    paths.update({"server/CheLineMCP": binary, "LICENSE": package.parent / "LICENSE"})
    archive = package / ".build" / f"{name}-{version}-macos-{platform.machine()}.zip"
    with tempfile.TemporaryDirectory(dir=archive.parent) as staging:
        temp = Path(staging) / archive.name
        with ZipFile(temp, "x", compression=ZIP_DEFLATED) as output:
            for key, path in paths.items():
                if path.is_symlink() or not path.is_file():
                    raise SystemExit("Invalid plugin input")
                output.write(path, name + "/" + key)
        os.replace(temp, archive)
    print(archive.name)


if __name__ == "__main__":
    main()
