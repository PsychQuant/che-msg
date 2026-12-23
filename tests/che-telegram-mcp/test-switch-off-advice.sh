#!/bin/bash
# The advice for switching off one of the plugin's two servers names a way that
# works (PsychQuant/che-msg#169).
#
# It used to be `disabledMcpjsonServers`, which only covers the servers of a
# project's .mcp.json: tried on Claude Code 2.1.357, a plugin's server starts
# all the same. `deniedMcpServers` in the user's settings and the /mcp panel
# work, and only with the full name `plugin:<plugin>:<server>`.
# What Claude Code does with a setting is not tested here, only what we say.
#
# spectra-scenario: telegram-plugin-setup / Advice for switching a server off / names that the plugin defines
#
# Usage:
#   bash tests/che-telegram-mcp/test-switch-off-advice.sh
#   PLUGIN_UNDER_TEST=<copy> bash tests/che-telegram-mcp/test-switch-off-advice.sh
#
# Exit: 0 on all pass, 1 on any failure.

set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/switch-off-XXXXXX") || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
[ -n "$SCRATCH" ] && [ -d "$SCRATCH" ] || { echo "ERROR: cannot create a scratch directory" >&2; exit 1; }
trap 'rm -rf "$SCRATCH"' EXIT

python3 - "${PLUGIN_UNDER_TEST:-$ROOT/plugins/che-telegram-mcp}" "$SCRATCH" <<'PY'
import json, os, re, subprocess, sys

plugin, scratch = sys.argv[1:]
read = lambda name: open(os.path.join(plugin, name), encoding="utf-8").read()
name = json.loads(read(".claude-plugin/plugin.json"))["name"]
full = {server: f"plugin:{name}:{server}" for server in json.loads(read(".mcp.json"))}
failed = 0

def check(what, ok, found=""):
    global failed
    failed += not ok
    print(f"  {'✓' if ok else '✗'} {what}{'' if ok else f' — {found}'}")

def section(text, title):
    """The README section under the heading that starts with `title`."""
    match = re.search(rf"^### {re.escape(title)}.*?(?=^#{{2,3}} |\Z)", text, re.M | re.S)
    return match.group(0) if match else ""

def denied(text):
    """The servers that the settings examples in `text` deny. An example that is
    not JSON, or has another key, denies nothing, as in Claude Code."""
    names = []
    for example in re.findall(r"^[ ]*(\{.*?^\}|\{.*\})[ ]*$", text, re.M | re.S):
        try:
            entries = json.loads(example).get("deniedMcpServers", [])
        except ValueError:
            continue
        names += [entry.get("serverName") for entry in entries]
    return names

# The hook's own words, without its checks: HOME is empty, and the commands it
# looks things up with find nothing.
fake = os.path.join(scratch, "bin")
os.makedirs(fake)
for command in ("security", "curl"):
    os.symlink("/usr/bin/false", os.path.join(fake, command))
hook = subprocess.run(["/bin/bash", os.path.join(plugin, "hooks/check-mcp.sh")], capture_output=True, text=True,
                      env={"HOME": scratch, "PATH": f"{fake}:/usr/bin:/bin"}).stdout

readme = read("README.md")
guide = readme.split("\n### Changelog\n")[0]   # what older versions said stays as it was
skill = read("skills/telegram-messaging/SKILL.md")
track_a, track_b = section(guide, "Track A"), section(guide, "Track B")

print("Test: each example names the server in full")
check("README, personal account only", denied(track_a) == [full["telegram-bot"]], denied(track_a))
check("README, bot only", denied(track_b) == [full["telegram-all"]], denied(track_b))
check("SessionStart message", denied(hook) == [full["telegram-bot"]], denied(hook) or hook[-300:])
others = [n for text in (guide, skill) for n in re.findall(r'"serverName":\s*"([^"]*)"', text) if n not in full.values()]
check("no other name anywhere", not others, others)

print("Test: both ways are named in all three places")
for place, text in (("README", guide), ("SessionStart message", hook), ("skill", skill)):
    check(place, "deniedMcpServers" in text and "/mcp" in text, "deniedMcpServers or /mcp is missing")

print("Test: the setting that has no effect is not recommended")
check("SessionStart message", "disabledMcpjsonServers" not in hook, "it names disabledMcpjsonServers")
check("skill", "disabledMcpjsonServers" not in skill, "it names disabledMcpjsonServers")
old = [line for line in guide.splitlines() if "disabledMcpjsonServers" in line]
check("README, which only says that it has no effect", len(old) == 1 and "has no effect" in old[0], old)

print("Test: the user's settings file is named, not the project's")
for place, text in (("README, personal account only", track_a), ("README, bot only", track_b),
                    ("README, switching off", section(guide, "Switching off")), ("SessionStart message", hook), ("skill", skill)):
    files = re.findall(r"\S*\.claude/settings\S*\.json", text.replace("`", " "))
    check(place, files and set(files) == {"~/.claude/settings.json"}, files)

print("Test: the README's links lead to a section")
headings = [re.sub(r"[^\w\- ]", "", h.lower()).replace(" ", "-") for h in re.findall(r"^#+ (.+)$", readme, re.M)]
links = re.findall(r"\]\(#([^)]+)\)", guide)
check("links", sum("switch" in link for link in links) >= 2 and set(links) <= set(headings), sorted(set(links) - set(headings)))
check("the section names the /mcp panel", "The `/mcp` panel" in section(guide, "Switching off"), "no /mcp panel")

print("Test: the steps are in an order that works")
deny, install = track_b.find("deniedMcpServers"), track_b.find("/plugin install")
token, reconnect = track_b.find("TELEGRAM_BOT_TOKEN"), track_b.find("\n/mcp\n")
credentials, connect = track_a.find("TELEGRAM_API_HASH"), track_a.find("\n/mcp\n")
check("telegram-all is reconnected after its credentials are stored, before the login",
      0 <= credentials < connect < track_a.find("\n/che-telegram-mcp:auth"), f"credentials at {credentials}, /mcp at {connect}")
check("bot only denies telegram-all before the plugin is installed", 0 <= deny < install, f"deniedMcpServers at {deny}, /plugin install at {install}")
check("telegram-bot is reconnected after its token is stored", install < token < reconnect, f"token at {token}, /mcp at {reconnect}")

print(f"\n{'FAIL' if failed else 'PASS'}: {failed} failed")
sys.exit(1 if failed else 0)
PY
