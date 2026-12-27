#!/bin/bash
# Structural test for the che-archive-instagram plugin (#129), after tests/che-archive-lines/test-plugin-layout.sh,
# whose header explains the checks both have in common.
#
#   (a)  the plugin holds only the reviewed components, and neither plugin.json nor its entry in
#        marketplace.json declares hooks, servers or other components; both give the same version.
#   (b)  every command in the skill is one line that runs ${CLAUDE_PLUGIN_ROOT}/scripts/instagram-archive.sh,
#        with partner or archive, and names --profile and --url; the script is executable.
#   (c)  no $0, $(dirname) or unbraced $CLAUDE_PLUGIN_ROOT in the skill.
#   (d)  no path of one particular computer in the plugin.
#   (e)  the skill pre-approves nothing: only the keys name, description, argument-hint and
#        disable-model-invocation, and no !`command` or ```! block.
#   (f)  disable-model-invocation is the literal true.
#   (n)  name: archive-instagram.
#   (o)  the skill says that the official export exists and was not tried, that the terms were not checked
#        and that the real page was not used, all before the partner command; it asks for the user's
#        confirmation between partner and archive; it calls exit code 3 incomplete. The README says too that
#        nothing was run on the real page.
#   (j)  install references name the marketplace this repository publishes (tests/lib/install_refs.py).
#   (fm) the frontmatter stays in the subset both YAML readers agree on (tests/lib/frontmatter_subset.py).
#
# What `swift build` leaves in instagram-archive/.build and .swiftpm is not part of the plugin (git ignores
# it) and is not checked. Every check fails closed.
#
# Usage:
#   bash tests/che-archive-instagram/test-plugin-layout.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PLUGIN_DIR="$REPO_DIR/plugins/che-archive-instagram"

FAILURES=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAILURES=$((FAILURES + 1)); }

[ -d "$PLUGIN_DIR" ] || { echo "FAIL plugin directory not found"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "FAIL python3 not found — no check can run"; exit 1; }

echo "test-plugin-layout.sh (#129)"

# spectra-scenario: instagram-archive / The skill in the plugin / what is checked in the skill
# A function, because bash 3.2 cannot parse a backquote in a here-document inside $( ).
run_checks() {
PYTHONDONTWRITEBYTECODE=1 python3 - "$PLUGIN_DIR" "$REPO_DIR" <<'EOF'
import json, os, re, shutil, sys, tempfile

try:
    import yaml
except ImportError:
    raise SystemExit("PyYAML is required (pip install pyyaml)")

plugin, repo = sys.argv[1:3]
sys.path.insert(0, os.path.join(repo, "tests", "lib"))
import frontmatter_subset as fs
import install_refs

NAME = "che-archive-instagram"
SCRIPT = "${CLAUDE_PLUGIN_ROOT}/scripts/instagram-archive.sh"
problems = []
def bad(tag, message): problems.append(f"{tag} {message}")

# The checks run on a copy without build products.
scratch = tempfile.TemporaryDirectory()
root = os.path.join(scratch.name, NAME)
shutil.copytree(plugin, root, symlinks=True, ignore=shutil.ignore_patterns(".build", ".swiftpm", ".DS_Store"))

# ---------- (a) ----------
expected = {
    "": [".claude-plugin", "CHANGELOG.md", "README.md", "instagram-archive", "scripts", "skills"],
    ".claude-plugin": ["plugin.json"],
    "scripts": ["instagram-archive.sh", "instagram-page.js"],
    "skills": ["archive-instagram"],
    "skills/archive-instagram": ["SKILL.md"],
    "instagram-archive": ["Package.swift", "Sources", "Tests"],
}
for rel, want in expected.items():
    path = os.path.join(root, rel)
    got = sorted(os.listdir(path)) if os.path.isdir(path) else None
    if got != want:
        bad("a", f"{rel or '.'}/ contains {got}, expected exactly {want}")

def load(path):
    try:
        return json.load(open(path, encoding="utf-8"))
    except (OSError, ValueError) as error:
        bad("a", f"{os.path.basename(path)} cannot be read ({error})")
        return {}

manifest = load(os.path.join(root, ".claude-plugin", "plugin.json"))
extra = set(manifest) - {"name", "version", "description", "author", "homepage", "repository", "license", "keywords"}
if extra:
    bad("a", f"plugin.json declares {sorted(extra)}")
market = load(os.path.join(repo, ".claude-plugin", "marketplace.json"))
entries = [e for e in market.get("plugins", []) if e.get("name") == NAME]
if len(entries) != 1:
    bad("a", f"marketplace.json has {len(entries)} {NAME} entries, expected 1")
for entry in entries[:1]:
    extra = set(entry) - {"name", "version", "description", "author", "source", "category"}
    if extra:
        bad("a", f"marketplace entry declares {sorted(extra)}")
    if entry.get("source") != f"./plugins/{NAME}":
        bad("a", f"marketplace entry source is {entry.get('source')!r}")
    if entry.get("version") != manifest.get("version"):
        bad("a", f"versions differ: marketplace {entry.get('version')}, plugin.json {manifest.get('version')}")

# ---------- the skill ----------
skill = os.path.join(root, "skills", "archive-instagram", "SKILL.md")
front, raw, body = None, None, None
if not os.path.isfile(skill):
    for tag in ("fm", "b", "c", "e", "f", "n", "o"):
        bad(tag, "SKILL.md is missing — cannot check")
else:
    block, body = fs.split(open(skill, encoding="utf-8-sig", newline="").read())
    reasons = ["is not there"] if block is None else fs.subset_problems(block)
    for reason in reasons:
        bad("fm", f"frontmatter {reason}")
    if reasons:
        for tag in ("e", "f", "n"):
            bad(tag, "frontmatter cannot be trusted — cannot check")
    else:
        front = yaml.safe_load(block) or {}
        raw = yaml.load(block, Loader=yaml.BaseLoader) or {}

if front is not None:
    extra = {str(key) for key in set(front) | set(raw)} - {"name", "description", "argument-hint", "disable-model-invocation"}
    if extra:
        bad("e", f"frontmatter sets keys outside the reviewed set: {sorted(extra)}")
    key = "disable-model-invocation"
    if not (front.get(key) is True and str(raw.get(key, "")).strip().lower() == "true"):
        bad("f", f"{key} is not the unquoted literal true (found {raw.get(key)!r})")
    if front.get("name") != "archive-instagram":
        bad("n", f"name must be archive-instagram (found {front.get('name')!r})")

script = os.path.join(root, "scripts", "instagram-archive.sh")
if not (os.path.isfile(script) and os.access(script, os.X_OK)):
    bad("b", "scripts/instagram-archive.sh is missing or not executable")

if body is not None:
    blocks = re.findall(r"^```[^\n]*\n(.*?)^```", body, re.M | re.S)
    commands = [line for block in blocks for line in block.splitlines() if line.strip()]
    verbs = []
    for command in commands:
        match = re.fullmatch(re.escape(f'"{SCRIPT}"') + r" (partner|archive)((?: --[a-z]+ '<[^'<>]+>')+)", command)
        flags = re.findall(r"--[a-z]+", match.group(2)) if match else []
        want = {"partner": ["--profile", "--url"], "archive": ["--profile", "--url", "--partner", "--output"]}
        if not match or flags != want[match.group(1)]:
            bad("b", f"not a reviewed command: {command}")
        else:
            verbs.append(match.group(1))
    if verbs != ["partner", "archive"]:
        bad("b", f"the commands have to be partner, then archive; found {verbs}")
    if len(re.findall(r"instagram-archive\.sh", body)) != len(verbs):
        bad("b", "the script is named outside its two commands")

    if re.search(r"\$\{?0|\$\(dirname|\$CLAUDE_PLUGIN_ROOT", body):
        bad("c", "skill derives a path from $0 or dirname, or leaves out the braces")
    if re.search(r"!`|```!", body):
        bad("e", "skill body has a !`command` or ```! block")

    partner, archive = (body.find(f'"{SCRIPT}" {verb}') for verb in ("partner", "archive"))
    before, between = body[:max(partner, 0)], body[max(partner, 0):max(archive, 0)]
    for what, words in {
        "the official export and that it was not tried": ["匯出你的資訊", "沒有試過"],
        "that the terms were not checked": ["沒有查過 Instagram 的使用條款"],
        "that the real page was not used": ["沒有在真的 Instagram 頁面上跑過"],
    }.items():
        if not all(word in before for word in words):
            bad("o", f"skill does not say {what} before its first command")
    if "使用者確認之後才做" not in between:
        bad("o", "skill does not ask for confirmation between partner and archive")
    if not re.search(r"^\| 3 \| \*\*不完整\*\*", body, re.M):
        bad("o", "skill does not call exit code 3 incomplete")

readme = os.path.join(root, "README.md")
if not os.path.isfile(readme) or "沒有在真的 Instagram 頁面上跑過" not in open(readme, encoding="utf-8", errors="replace").read():
    bad("o", "README does not say that nothing was run on the real page")

# ---------- (d) ----------
patterns = [r"/Users/[^/\s`'\"]+/", r"/home/[^/\s`'\"]+/", r"CloudStorage/", r"Dropbox/", r"Mobile Documents/"]
for directory, _, files in os.walk(root):
    for name in files:
        path = os.path.join(directory, name)
        data = open(path, "rb").read()
        text = data.decode("utf-16" if data.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8", errors="replace")
        if any(re.search(pattern, text) for pattern in patterns):
            bad("d", f"{os.path.relpath(path, root)} contains a path of one computer")

# ---------- (j) ----------
for message in install_refs.problems(NAME, root, repo):
    bad("j", message)

print("\n".join(problems))
EOF
}
OUT=$(run_checks)
RC=$?
if [ "$RC" -ne 0 ]; then
    echo "FAIL parser crashed (exit $RC) — nothing was checked:"
    printf '%s\n' "$OUT" | sed 's/^/    /'
    exit 1
fi

report() {  # $1 = tag, $2 = description when clean
    local lines
    lines=$(printf '%s\n' "$OUT" | sed -n "s/^$1 //p")
    if [ -n "$lines" ]; then
        fail "($1) $2"$'\n'"$(printf '%s\n' "$lines" | sed 's/^/    /')"
    else
        pass "($1) $2"
    fi
}

report a  "only the reviewed components, one marketplace entry, equal versions"
report fm "the skill has frontmatter Claude Code reads the same way"
report b  "the skill runs only the launcher, with --profile and --url"
report c  "no \$0, \$(dirname) or unbraced \$CLAUDE_PLUGIN_ROOT"
report d  "no path of one computer in the plugin"
report e  "pre-approves nothing; no other keys or !\`command\` blocks"
report f  "disable-model-invocation: true"
report n  "name: archive-instagram"
report o  "says what was not tried, has the user confirm, calls exit code 3 incomplete"
report j  "the plugin and the repository README name the marketplace this repository publishes"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES check(s) failed"; exit 1; fi
echo "all checks passed"
