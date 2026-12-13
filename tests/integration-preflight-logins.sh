#!/usr/bin/env bash
# Offline preflight probes: fake provider commands, no model calls or tmux server.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
mkdir -p "$t/bin" "$t/login-bin" "$t/home/runs" "$t/other home/runs"
real_bash=$(command -v bash); real_python=$(command -v python3)
# An explicit PATH never reaches an installed provider; login-only Codex proves discovery uses a login shell.
for c in tmux python3 awk sed grep tr cut head tail wc date seq sleep paste cat mkdir mktemp chmod mv rm env ps dirname basename readlink; do
  p=$(command -v "$c") || { echo "needs $c"; exit 2; }
  ln -s "$p" "$t/bin/$c"
done
printf '#!%s\nif [ "${1:-}" = -lc ]; then shift; export PATH="$PREFLIGHT_LOGIN_BIN:$PATH"; set -- -c "$@"; fi\nexec %q --noprofile --norc "$@"\n' "$real_bash" "$real_bash" > "$t/bin/bash"
rs_fake_claude "$t/login-bin/claude" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$PREFLIGHT_TMP/claude-calls"
case "$*" in
  --version) echo '2.1.337 (Claude Code)' ;;
  'auth status') cat "$PREFLIGHT_TMP/auth.json" ;;
  '-p '*) echo OK ;;
  *) exit 91 ;;
esac
SH
printf '#!%s\nexec %q %q %q "$@"\n' "$real_bash" "$real_python" "$root/tests/lib/fake-codex.py" "$t" > "$t/login-bin/codex"
chmod +x "$t/bin/bash" "$t/login-bin/codex"
cat > "$t/bin/timeout" <<'SH'
#!/usr/bin/env bash
echo "$1" >> "$PREFLIGHT_TMP/timeout-calls"
shift
[ ! -e "$PREFLIGHT_TMP/timeout-exit" ] || exit 124
exec "$@"
SH
chmod +x "$t/bin/timeout"
printf '{"hasCompletedOnboarding":true,"projects":{"%s/runs":{"hasTrustDialogAccepted":true}}}\n' "$t/home" > "$t/home/.claude.json"
"$real_python" - "$root" "$t" <<'PY'
import datetime as dt
import json
import os
from pathlib import Path
import re
import subprocess
import sys

root, tmp = map(Path, sys.argv[1:])
fixture = json.loads((root / "tests/fixtures-auth/claude-status.json").read_text())
passed = failed = 0

def check(condition, label, detail=""):
    global passed, failed
    if condition:
        passed += 1
        print("  ok    " + label, flush=True)
    else:
        failed += 1
        print("  FAIL  " + label + (": " + detail if detail else ""), flush=True)

check(fixture.get("loggedIn") is True and fixture.get("authMethod") == "claude.ai"
      and isinstance(fixture.get("loginExpiresAt"), str), "real auth-status contract contains every field read")
dt.datetime.fromisoformat(fixture["loginExpiresAt"].replace("Z", "+00:00"))
codex_version = (root / "tests/fixtures-auth/codex-version.txt").read_text().strip()
check(re.fullmatch(r"codex-cli [0-9]+\.[0-9]+\.[0-9]+", codex_version) is not None,
      "real Codex version contract contains the fields read")
(tmp / "version-text").write_text(codex_version + "\n")
env = {"HOME": str(tmp / "home"), "PATH": str(tmp / "bin"), "REMOTE_SESSION_HOST": "local",
       "REMOTE_SESSION_RUNS": str(tmp / "home/runs"), "PREFLIGHT_TMP": str(tmp),
       "PREFLIGHT_LOGIN_BIN": str(tmp / "login-bin"), "CODEX_HOME": str(tmp / "inherited-codex-home")}
auth = dict(fixture)
private_values = [v for v in fixture.values() if isinstance(v, str) and v.startswith("private-")]
private_values += ["private-account", "organization-private", "account-private", "private-status-stderr"]

def run(*args, default_model=None):
    (tmp / "auth.json").write_text(json.dumps(auth, indent=2))
    e = dict(env)
    if default_model is not None:
        e["REMOTE_SESSION_MODEL"] = default_model
    result = subprocess.run([str(tmp / "bin/bash"), str(root / "bin/remote-session"), "preflight", *args],
                            env=e, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    check(not any(s in result.stdout for s in private_values),
          "provider account details stay private", result.stdout)
    return result.returncode, result.stdout

now = dt.datetime.now(dt.timezone.utc)
for days, prefix, wording in [(30, "ok", "ends"), (3, "warn", "ends"), (-1, "warn", "login ended"),
                              (7 + 1/24, "ok", "ends"), (7 - 1/24, "warn", "ends")]:
    end = now + dt.timedelta(days=days)
    auth["loginExpiresAt"] = end.isoformat().replace("+00:00", "Z")
    rc, out = run()
    row = next((line for line in out.splitlines() if "logged in," in line), "")
    check(rc == 0 and row.startswith("  " + prefix + " ") and wording + " " + end.strftime("%Y-%m-%d") in row
          and (("claude auth login" in row) == (prefix == "warn")),
          f"Claude expiry {days} days: {prefix}, UTC date, unchanged exit", f"exit {rc}: {out}")

# Crossing a UTC day and comparing instants both matter; local date truncation is wrong.
end = (now + dt.timedelta(days=30)).replace(hour=0, minute=30, second=0)
auth["loginExpiresAt"] = end.astimezone(dt.timezone(dt.timedelta(hours=-7))).isoformat()
rc, out = run()
check(rc == 0 and "ends " + end.strftime("%Y-%m-%d") in out, "offset expiry prints its UTC date", out)
for fraction in ("1", "12", "1234", "12345", "123456789"):
    auth["loginExpiresAt"] = end.strftime("%Y-%m-%dT%H:%M:%S") + "." + fraction + "Z"
    rc, out = run()
    check(rc == 0 and "ends " + end.strftime("%Y-%m-%d") in out,
          "fractional expiry is accepted: " + fraction, out)
for expiry in [None, "missing", "invalid-date", 123, "2027-01-02T04:19:50"]:
    if expiry == "missing":
        auth.pop("loginExpiresAt", None)
    else:
        auth["loginExpiresAt"] = expiry
    rc, plain = run()
    check(rc == 0 and "  ok    logged in, claude.ai\n" in plain and "  warn " not in plain,
          f"unknown expiry {expiry!r} keeps today's login line", plain)
rc, explicit = run("--cli", "claude")
check(rc == 0 and explicit == plain, "explicit Claude equals the default", explicit)
auth["loggedIn"] = False
rc, out = run()
check(rc == 5 and "FAIL  not logged in" in out, "Claude signed out keeps exit 5", out)
auth["loggedIn"] = True

claude_before = (tmp / "claude-calls").read_text()
(tmp / "login-exit").write_text("0")
(tmp / "version-noise").touch()
timeouts_before = (tmp / "timeout-calls").read_text().splitlines()
rc, out = run("--cli", "codex", default_model="a-configured-model")
check(rc == 0 and "ok    codex signed in" in out and "ok    " + codex_version in out
      and not any(s in out for s in ("ends ", "model ", "onboarding", "folder trust")),
      "Codex signed in checks version and login, ignores the default model", out)
calls = [json.loads(line) for line in (tmp / "preflight-calls.jsonl").read_text().splitlines()] if (tmp / "preflight-calls.jsonl").exists() else []
check([c["args"] for c in calls] == [["--version"], ["login", "status"]]
      and (tmp / "claude-calls").read_text() == claude_before,
      "Codex uses only version and login status, never a model or Claude", str(calls))
check(all(c["codex_home"] == env["CODEX_HOME"] for c in calls) and len(calls) == 2,
      "without --home the configured CODEX_HOME remains", str(calls))
timeouts = (tmp / "timeout-calls").read_text().splitlines()[len(timeouts_before):]
check(timeouts == ["30", "30"], "Codex version and login probes use bounded execution", str(timeouts))
(tmp / "login-exit").write_text("1")
rc, out = run("--cli", "codex")
check(rc == 5 and "FAIL  codex not signed in: run `codex login` as this account" in out,
      "Codex signed out fails with the login command regardless of output", out)
(tmp / "login-exit").write_text("0")
rc, out = run("--home", str(tmp / "other home"), "--cli", "codex")
calls = [json.loads(line) for line in (tmp / "preflight-calls.jsonl").read_text().splitlines()] if (tmp / "preflight-calls.jsonl").exists() else []
check(rc == 0 and len(calls) >= 2 and all(c["home"] == str(tmp / "other home") and c["codex_home"] is None for c in calls[-2:]),
      "Codex --home changes HOME and clears CODEX_HOME for both probes", f"{rc}: {out}; {calls}")
(tmp / "login-bin/codex").rename(tmp / "codex.saved")
rc, out = run("--cli", "codex")
check(rc == 5 and "FAIL  codex not on a login shell's PATH" in out, "missing Codex fails on the login shell's PATH", out)
(tmp / "codex.saved").rename(tmp / "login-bin/codex")
(tmp / "bin/paste").rename(tmp / "paste.saved")
rc, out = run("--cli", "codex")
check(rc == 5 and "paste missing (a standard tool" in out, "Codex keeps the standard-tools checks", out)
(tmp / "paste.saved").rename(tmp / "bin/paste")
(tmp / "timeout-exit").touch()
rc, out = run("--cli", "codex")
check(rc == 5 and "FAIL  codex version unavailable" in out and "FAIL  codex not signed in" in out,
      "a timed-out Codex probe fails preflight", out)
(tmp / "timeout-exit").unlink()
(tmp / "bin/timeout").rename(tmp / "timeout.saved")
rc, out = run("--cli", "codex")
check(rc == 0 and "ok    codex signed in" in out, "Codex also works without a timeout command", out)
(tmp / "timeout.saved").rename(tmp / "bin/timeout")

for args in [("--cli", "other"), ("--cli",), ("--cli", "codex", "--model", "haiku"),
             ("--model", "haiku", "--cli", "codex")]:
    before = (tmp / "preflight-calls.jsonl").read_text() if (tmp / "preflight-calls.jsonl").exists() else ""
    rc, out = run(*args)
    after = (tmp / "preflight-calls.jsonl").read_text() if (tmp / "preflight-calls.jsonl").exists() else ""
    check(rc == 64 and before == after and (tmp / "claude-calls").read_text() == claude_before,
          "invalid options rejected before a provider call: " + " ".join(args), f"{rc}: {out}")
print(f"\n{passed} passed, {failed} failed", flush=True)
sys.exit(1 if failed else 0)
PY
