"""Offline CLI and binary checks. Never invokes a GUI command."""
from pathlib import Path
import re
import subprocess
import sys

exe = Path(sys.argv[1]).resolve()
help_text = subprocess.check_output([exe, "--help"], text=True, timeout=5)
assert all(word in help_text for word in ("inspect", "panel", "save", "test-panel"))
for bad in ([], ["test-panel", "--save"], ["test-panel", "--current-panel"], ["panel", "--wait-menu"], ["save", "--key", "return"],
            ["inspect", "--current-panel"], ["panel", "--current-panel"],
            ["panel", "--guided"], ["save", "--guided", "--current-panel"],
            ["save", "--finish"], ["save", "--finish", "../private"], ["save", "--finish", "LINE-xyz"],
            ["panel", "--finish", "LINE-00000000-0000-4000-8000-000000000001"],
            ["inspect", "--choose-folder"], ["save", "--choose-folder", "/some/path"],
            ["save", "--current-panel", "/unsanctioned"], ["save", "--wait-menu"],
            ["inspect", "--click"], ["save", "0", "20"], ["send"]):
    trial = subprocess.run([exe, *bad], capture_output=True, timeout=5)
    assert trial.returncode == 2 and not trial.stdout

imports = subprocess.check_output(["/usr/bin/nm", "-u", exe], text=True, timeout=10)
assert "_AXUIElementPerformAction" in imports
assert "_CGEventCreateKeyboardEvent" in imports
assert "_CGEventPostToPid" in imports
assert all(option in help_text for option in ("--current-panel", "--choose-folder", "--guided", "--finish"))
for forbidden in ("CGEventCreateMouseEvent", "CGEventCreateScrollWheelEvent",
                  "CGWarpMouseCursorPosition", "CGDisplayMoveCursorToPoint",
                  "CGPostMouseEvent", "CGEventPostToPSN", "CGPostKeyboardEvent",
                  "AXUIElementPostKeyboardEvent", "NSPasteboard", "CGWindowListCreateImage",
                  "SCStream", "NSAppleScript", "CGEventSetLocation"):
    assert forbidden not in imports, forbidden
assert not re.search(r"_CGEventPost$", imports, re.M)
print("PASS capture CLI, no linked pointer injection, global key posting, clipboard or capture APIs")
