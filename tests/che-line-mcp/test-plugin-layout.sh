#!/bin/bash
# Structural test for the che-line-mcp plugin (PsychQuant/che-msg#207). Guards
# what `claude plugin validate` does not check:
#
#   (a)  bin/ holds only executable *-wrapper.sh files (dotfiles ignored):
#        files in bin/ go on the Bash tool's PATH.
#   (a2) lib/ holds exactly the files of che-telegram-mcp's lib/, as regular
#        files with the same bytes: the plugins share one download library, and
#        a plugin cannot read another plugin's files. The wrapper sets
#        DOWNLOAD_PLUGIN to this plugin's name exactly once.
#   (b)  .mcp.json declares exactly one server, `line`, with no arguments,
#        whose command is ${CLAUDE_PLUGIN_ROOT}/bin/che-line-mcp-wrapper.sh, an
#        executable file.
#   (b2) the wrapper assigns DESIRED_VERSION exactly once, at the start of a
#        line, as a literal x.y.z, and it equals the version the server reports
#        (LineMCPServer in che-line-mcp/).
#   (b3) the wrapper assigns SHA256_PIN_VERSION and SHA256_PIN exactly once
#        each, at the start of a line, as literals: both empty (no release
#        carries the asset yet; the wrapper then downloads nothing), or the
#        first equal to DESIRED_VERSION and the second 64 lowercase hex digits.
#   (c)  plugin.json is named che-line-mcp with an x.y.z version, and
#        marketplace.json lists it with the same version and description and
#        the source ./plugins/che-line-mcp.
#   (d)  every tool the README's section 七項工具 names is one the server
#        defines, and there are seven.
#   (e)  the README's manual install downloads and records DESIRED_VERSION, and
#        names no other version of the binary; the CHANGELOG section of the
#        plugin's version names it too.
#   (g)  the README keeps the notes users need: the macOS version, the
#        permission commands for the installed binary, the two variables and
#        how to build.
#   (h)  che-msg is a public repository: no plugin file and not
#        che-line-mcp/README.md holds a local home path or an e-mail address.
#   (j)  the plugin sends users to the marketplace this repository publishes
#        and the wrapper's docsUrl points at a README heading
#        (tests/lib/install_refs.py, with docs_url_required).
#   (k)  the code of the wrapper and of lib/ (comments and messages aside)
#        calls no `security`, `open` or `osascript` and exports nothing, and
#        every exec in the wrapper starts a binary with --exports alone.
#
# server/ (a binary put there for the local package, ignored by git) is not
# read. Every check fails closed: if a file it needs is missing or its parser
# breaks, the test fails.
#
# Usage:
#   bash tests/che-line-mcp/test-plugin-layout.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PLUGIN_DIR="$REPO_ROOT/plugins/che-line-mcp"
LIB_DIR="$REPO_ROOT/tests/lib"

FAILURES=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAILURES=$((FAILURES + 1)); }

if [ ! -d "$PLUGIN_DIR" ]; then
    echo "FAIL plugin directory not found: $PLUGIN_DIR"
    exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
    echo "FAIL python3 not found — no check can run"
    exit 1
fi
if [ ! -f "$LIB_DIR/install_refs.py" ]; then
    echo "FAIL tests/lib/install_refs.py not found — check (j) cannot run"
    exit 1
fi

echo "test-plugin-layout.sh (che-line-mcp) — $PLUGIN_DIR"

# In a function: the bash of macOS (3.2) cannot parse a here-document with a
# backquote inside $( ).
run_checks() {
    python3 - "$@" <<'EOF'
import glob, json, os, re, sys

root, repo, lib = sys.argv[1:4]
sys.path.insert(0, lib)
problems = []
def bad(tag, msg): problems.append(f"{tag} {msg}")

PLUGIN = "che-line-mcp"
SERVER = "line"
WRAPPER = "che-line-mcp-wrapper.sh"

def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()

# ---------- server sources: tools and reported version ----------
core = os.path.join(repo, "che-line-mcp", "Sources", "CheLineMCPCore")
server_version = re.findall(r'static let version = "([^"]+)"', read(os.path.join(core, "Server.swift")))
if len(server_version) != 1:
    raise SystemExit(f"cannot read one server version (found {server_version})")
# Tool names are the strings of the `case` lines of Route and the operations.
declared = [os.path.join(core, "Catalog.swift"),
            os.path.join(repo, "che-line-mcp", "Sources", "LineLocalReader", "Query.swift")]
defined = {name for path in declared for line in read(path).splitlines() if line.lstrip().startswith("case ")
           for name in re.findall(r'"([a-z]+(?:_[a-z]+)+)"', line)}
if not {"get_chats", "download_chat_history"} <= defined:
    raise SystemExit(f"cannot read the server's tool names from Catalog.swift and Query.swift (found {sorted(defined)})")

# ---------- (a) bin/ ----------
bindir = os.path.join(root, "bin")
if not os.path.isdir(bindir):
    bad("a", "bin/ is missing")
else:
    for name in sorted(os.listdir(bindir)):
        if name.startswith("."):
            continue
        p = os.path.join(bindir, name)
        if not name.endswith("-wrapper.sh"):
            bad("a", f"bin/{name} is not an MCP wrapper (only *-wrapper.sh belongs on PATH)")
        elif not os.access(p, os.X_OK):
            bad("a", f"bin/{name} is not executable")

# ---------- (a2) lib/ is che-telegram-mcp's ----------
libdir = os.path.join(root, "lib")
other_lib = os.path.join(repo, "plugins", "che-telegram-mcp", "lib")
def names(d):
    return {n for n in os.listdir(d) if not n.startswith(".")} if os.path.isdir(d) and not os.path.islink(d) else set()
for name in sorted(names(libdir) | names(other_lib) | {"download.sh", "startup-error.sh"}):
    mine, other = os.path.join(libdir, name), os.path.join(other_lib, name)
    if os.path.islink(mine) or not os.path.isfile(mine):
        bad("a2", f"lib/{name} is not a regular file in the plugin")
    elif not os.path.isfile(other):
        bad("a2", f"lib/{name} has no counterpart in plugins/che-telegram-mcp/lib/ to compare with")
    elif open(mine, "rb").read() != open(other, "rb").read():
        bad("a2", f"lib/{name} differs from plugins/che-telegram-mcp/lib/{name}: make the same change in both")

# ---------- (b) / (b2) / (b3) / (k) .mcp.json and the wrapper ----------
cfg = json.loads(read(os.path.join(root, ".mcp.json")))
servers = cfg.get("mcpServers", cfg)
if not isinstance(servers, dict) or list(servers) != [SERVER]:
    bad("b", f".mcp.json must declare exactly one server, {SERVER!r}; found {list(servers) if isinstance(servers, dict) else servers!r}")
spec = servers.get(SERVER, {}) if isinstance(servers, dict) else {}
if spec.get("command") != "${CLAUDE_PLUGIN_ROOT}/bin/" + WRAPPER:
    bad("b", f"{SERVER}: command is not ${{CLAUDE_PLUGIN_ROOT}}/bin/{WRAPPER}: {spec.get('command')!r}")
if spec.get("args"):
    bad("b", f"{SERVER}: the wrapper takes no arguments, but .mcp.json gives {spec['args']!r}")
wrapper_path = os.path.join(root, "bin", WRAPPER)
desired = None
if not (os.path.isfile(wrapper_path) and os.access(wrapper_path, os.X_OK)):
    bad("b", f"bin/{WRAPPER} is not an executable file")
else:
    code = [l for l in read(wrapper_path).splitlines() if not l.lstrip().startswith("#")]
    def assigned(var, form):
        found = [l for l in code if re.search(r"(^|[\s;&|(])" + var + "=", l)]
        literal = [m.group(1) for m in (re.match(r'^' + var + r'="(' + form + r')"$', l) for l in found) if m]
        return literal[0] if len(found) == 1 and len(literal) == 1 else None
    desired = assigned("DESIRED_VERSION", r"[0-9]+\.[0-9]+\.[0-9]+")
    if desired is None:
        bad("b2", f"{WRAPPER} must assign DESIRED_VERSION exactly once, as a literal x.y.z")
    elif desired != server_version[0]:
        bad("b2", f"DESIRED_VERSION {desired} differs from the version the server reports ({server_version[0]})")
    pin_version = assigned("SHA256_PIN_VERSION", r"(?:[0-9]+\.[0-9]+\.[0-9]+)?")
    pin = assigned("SHA256_PIN", r"(?:[0-9a-f]{64})?")
    if pin_version is None:
        bad("b3", f"{WRAPPER} must assign SHA256_PIN_VERSION exactly once, as a literal x.y.z or empty")
    if pin is None:
        bad("b3", f"{WRAPPER} must assign SHA256_PIN exactly once, as a literal of 64 lowercase hex digits or empty")
    if pin_version is not None and pin is not None:
        if bool(pin_version) != bool(pin):
            bad("b3", f"{WRAPPER} sets only one of SHA256_PIN_VERSION and SHA256_PIN")
        elif pin_version and pin_version != desired:
            bad("b3", f"{WRAPPER} pins a sha256 for v{pin_version}, but DESIRED_VERSION is {desired}")
    named = [l for l in code if re.search(r"(^|[\s;&|(])DOWNLOAD_PLUGIN=", l)]
    if len(named) != 1 or not re.match(r'^DOWNLOAD_PLUGIN="' + PLUGIN + r'"(\s+#.*)?$', named[0]):
        bad("a2", f"{WRAPPER} must set DOWNLOAD_PLUGIN=\"{PLUGIN}\" exactly once (found {named})")
    starts = [l.strip() for l in code if re.search(r"(^|[\s;&|(])exec\s", l)]
    if not starts:
        bad("k", f"{WRAPPER} has no exec line")
    for line in starts:
        if not re.search(r'(^|[\s;&|(])exec "\$[A-Z_]+(/server/\$BINARY_NAME)?" --exports$', line):
            bad("k", f"{WRAPPER} starts something other than a binary with --exports: {line}")
for path in [wrapper_path] + sorted(glob.glob(os.path.join(libdir, "*"))):
    if not os.path.isfile(path):
        continue             # reported by (b) or (a2)
    rel = os.path.relpath(path, root)
    for n, line in enumerate(read(path).splitlines(), 1):
        if line.lstrip().startswith(("#", "echo ")):
            continue
        # A command: at the start of the line, or after an operator or a word
        # that a command follows.
        called = re.search(r"(?:^\s*|[;&|(`!]\s*|\b(?:exec|then|do|else)\s+)(?:/usr/bin/)?(security|open|osascript)(?=\s|$)", line)
        if called:
            bad("k", f"{rel}:{n} calls {called.group(1)}: {line.strip()}")
        if re.search(r"(^|[\s;&|(])export(\s|$)", line):
            bad("k", f"{rel}:{n} exports a variable: {line.strip()}")

# ---------- (c) plugin.json and marketplace.json ----------
manifest = json.loads(read(os.path.join(root, ".claude-plugin", "plugin.json")))
version = str(manifest.get("version", ""))
if manifest.get("name") != PLUGIN:
    bad("c", f"plugin.json name is {manifest.get('name')!r}, not {PLUGIN!r}")
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
    bad("c", f"plugin.json version {version!r} is not x.y.z")
market = json.loads(read(os.path.join(repo, ".claude-plugin", "marketplace.json")))
entries = [e for e in market.get("plugins", []) if e.get("name") == PLUGIN]
if len(entries) != 1:
    bad("c", f"marketplace.json lists {PLUGIN} {len(entries)} time(s)")
else:
    for key in ("version", "description"):
        if entries[0].get(key) != manifest.get(key):
            bad("c", f"marketplace.json and plugin.json differ in {key}: {entries[0].get(key)!r}, {manifest.get(key)!r}")
    if entries[0].get("source") != "./plugins/" + PLUGIN:
        bad("c", f"marketplace.json source is {entries[0].get('source')!r}")

# ---------- (d) the README's tools ----------
readme = read(os.path.join(root, "README.md"))
m = re.search(r"(?m)^## 七項工具\n(.*?)(?=^## |\Z)", readme, re.S)
if not m:
    raise SystemExit("README has no '## 七項工具' section — cannot check (d)")
items = [l.split(" 只")[0].split(" 用")[0] for l in m.group(1).splitlines() if l.startswith("- ")]
listed = [t for l in items for t in re.findall(r"`([a-z_]+)`", l)]
for name in sorted(set(listed) - defined):
    bad("d", f"{name} is in the README's tool list but not in the server's catalog")
if len(listed) != 7 or len(set(listed)) != 7:
    bad("d", f"the README lists {len(listed)} tools, not seven different ones: {listed}")

# ---------- (e) versions in the documents ----------
if desired:
    url = f"https://github.com/PsychQuant/che-msg/releases/download/v{desired}/CheLineMCP"
    if f"curl -fL -C - {url} -o ~/bin/CheLineMCP.new" not in readme:
        bad("e", f"the README's manual install does not download {url}")
    if f"\necho {desired} > ~/bin/.CheLineMCP.version\n" not in readme:
        bad("e", f"the README's manual install does not record {desired}")
    for found in re.findall(r"releases/download/v([0-9.]+)/|echo ([0-9.]+) >|`CheLineMCP` ([0-9]+\.[0-9]+\.[0-9]+)|現在是 v([0-9]+\.[0-9]+\.[0-9]+)", readme):
        found = "".join(found)
        if found != desired:
            bad("e", f"the README names version {found} of the binary, but the wrapper pins {desired}")
    if f"外掛版本 {version}，" not in readme:
        bad("e", f"the README does not say 外掛版本 {version}")
    section = re.search(r"(?m)^## \[" + re.escape(version) + r"\][^\n]*\n(.*?)(?=^## |\Z)", read(os.path.join(root, "CHANGELOG.md")), re.S)
    if not section:
        bad("e", f"CHANGELOG.md has no section for {version}")
    elif f"`CheLineMCP` {desired}" not in section.group(1):
        bad("e", f"CHANGELOG.md's section {version} does not name `CheLineMCP` {desired}")

# ---------- (g) notes the README must keep ----------
for phrase in ("macOS 15", "~/bin/CheLineMCP --setup", "~/bin/CheLineMCP --check-accessibility",
               "CHE_LINE_MCP_BINARY", "CHE_LINE_MCP_INSTALL_WAIT", "swift build -c release"):
    if phrase not in readme:
        bad("g", f"README no longer mentions {phrase!r}")

# ---------- (h) public-repository hygiene ----------
public = [os.path.join(dp, f) for dp, _, fs in os.walk(root) for f in fs
          if os.path.relpath(dp, root).split(os.sep)[0] != "server"]
for path in public + [os.path.join(repo, "che-line-mcp", "README.md")]:
    rel = os.path.relpath(path, repo)
    text = open(path, encoding="utf-8", errors="replace").read()
    for pattern, what in ((r"/Users/[^/\s]+", "a local home path"),
                          (r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}", "an e-mail address")):
        for found in re.finditer(pattern, text):
            bad("h", f"{rel} holds {what}: {found.group(0)[:40]}")

# ---------- (j) install references ----------
import install_refs
for msg in install_refs.problems(PLUGIN, root, repo, docs_url_required=True):
    bad("j", msg)

print("\n".join(problems))
EOF
}
OUT=$(run_checks "$PLUGIN_DIR" "$REPO_ROOT" "$LIB_DIR")
RC=$?

if [ "$RC" -ne 0 ]; then
    echo "FAIL parser crashed (exit $RC) — every check below is UNVERIFIED, not passed:"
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

report a  "bin/ holds only executable *-wrapper.sh files"
report a2 "lib/ is byte-identical to che-telegram-mcp's, and the wrapper names this plugin to it"
report b  ".mcp.json declares only the line server, started by bin/che-line-mcp-wrapper.sh without arguments"
report b2 "the wrapper pins DESIRED_VERSION once, equal to the server's version"
report b3 "the wrapper's sha256 pin is for DESIRED_VERSION, or both its lines are empty"
report c  "plugin.json and marketplace.json agree on name, version, description and source"
report d  "the README lists seven tools, all defined by the server"
report e  "the README and the CHANGELOG name the pinned version"
report g  "the README keeps the permission, variable and build notes"
report h  "no home path or e-mail address in the public files"
report j  "the plugin and the repository README name the marketplace this repository publishes"
report k  "the wrapper only starts binaries with --exports, and calls no security, open or osascript"

echo
if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES check(s) failed"
    exit 1
fi
echo "all checks passed"
