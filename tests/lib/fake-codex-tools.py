"""Offline list commands wrapped around the shared terminal peer."""
import json
import os
from pathlib import Path
import sys

base = Path(sys.argv[1])
args = sys.argv[2:]
fixtures = Path(__file__).resolve().parents[1] / "fixtures-codex" / "tools"
if "--help" in args:
    print((fixtures / "help.txt").read_text())
    sys.exit(0)
data = json.loads((fixtures / "mcp.json").read_text())
how = (base / "tools-how").read_text().strip() if (base / "tools-how").exists() else ""
if how.startswith("name:"):
    data[0]["name"] = how[len("name:"):]
# codex_app is built in: the config does not define it, so no override can name it.
# "plugin-server" adds it from a plugin instead: listed enabled until --disable plugins drops it.
disabled = [args[i + 1] for i, value in enumerate(args[:-1]) if value == "--disable"]
if how == "plugin-server" and "plugins" in disabled:
    data = [row for row in data if row["name"] != "codex_app"]
known = {row["name"] for row in data} - {"codex_app"}
# Real Codex splits override keys on dots and keeps quotes in a segment's name.
for index, value in enumerate(args[:-1]):
    if value != "-c":
        continue
    key = args[index + 1].partition("=")[0]
    if key.startswith("mcp_servers.") and key.endswith(".enabled"):
        parts = key.split(".")
        if len(parts) != 3 or parts[1] not in known:
            error = (fixtures / "invalid-transport.txt").read_text()
            sys.stderr.write(error.replace('mcp_servers."alpha"', "mcp_servers." + parts[1]))
            sys.exit(1)
if "list" not in args:
    os.execv(str(base / "bin/codex-tui"), ["codex-tui"] + args)  # nosec B606 - a test fake that starts its own fixture script
with (base / "tool-calls.jsonl").open("a") as stream:
    stream.write(json.dumps(args) + "\n")
if "features" in args:
    rows = (fixtures / "features.txt").read_text().splitlines()
    missing = how[len("missing-"):] if how.startswith("missing-") else ""
    print("\n".join(row for row in rows if not missing or row.split()[0] != missing))
    sys.exit(0)
if "mcp" not in args:
    sys.exit(9)
checked = any(value.endswith(".enabled=false") for value in args)
if checked and how == "malformed":
    print("{}")
    sys.exit(0)
for row in data:
    if row["name"] == "codex_app":
        row["enabled"] = how in ("builtin-on", "plugin-server")
    else:
        row["enabled"] = how != "all-off" and (not checked or how == "server")
print(json.dumps(data))
