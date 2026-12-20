"""Authorization status must be non-interactive. Never invoke a real prompt."""
import json
from pathlib import Path
import subprocess
import sys

# spectra-scenario: line-ax-export / Check without prompting
for binary in sys.argv[1:]:
    exe = Path(binary).resolve(strict=True)
    status = subprocess.run([exe, "--check-accessibility"], timeout=6, capture_output=True)
    assert status.returncode in (0, 3), (exe.name, status.returncode)
    info = json.loads(status.stdout)
    assert info["status"] == ("granted" if status.returncode == 0 else "accessibility_required")
    assert info["target"] in ("jp.naver.line.mac", "system") and not info["requested"]
    for extra in (["--setup", "--check-accessibility"], ["--setup", "another.app"], ["--check-accessibility", "save"]):
        invalid = subprocess.run([exe, *extra], timeout=6, capture_output=True)
        assert invalid.returncode == 2 and not invalid.stdout
print("PASS accessibility status and strict setup arguments")
