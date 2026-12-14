#!/usr/bin/env bash
# integration-local-args.sh: a good start --mode, --model or screen --lines, or a cloud with a readable never-github, gets past the local side's checks and goes
# on to the host, the counterpart of unit-local-args.sh's refusals. The host is a name that never resolves, so each
# command reaches ssh and fails there, naming the host; nothing starts and no network is touched.
# Usage: tests/integration-local-args.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
RS=$here/bin/remote-session
rs_tmpdir
unset REMOTE_SESSION_MODEL; export REMOTE_SESSION_HOST=no-such-host.invalid XDG_CONFIG_HOME=$t/xdg
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }

echo "== a good start --mode and --model, and screen --lines, get past the local checks and fail at the unreachable host"
for args in "start n d --mode auto hi" "start n d --mode default --model opus hi" "start n d --mode plan --model 'opus[1m]' hi" "start n d --mode manual hi" "start n d --mode dontAsk hi" "start n d --mode acceptEdits --model claude-opus-5-5 hi" "start n d --mode bypassPermissions --model '' hi" "screen n --lines 0" "screen n --lines 40"; do
  eval "rs $args"
  # past the local checks, the only thing left to fail is the host that never resolves, and it names itself
  [ "$rc" != 64 ] && grep -q 'no-such-host' <<<"$out" && ok "$args: passes the local checks (exit $rc, then the unreachable host)" || bad "$args: exit $rc: $out"
done

echo "== cloud: a readable never-github, even one of only comments, gets past the local checks"
mkdir -p "$XDG_CONFIG_HOME/remote-session"
for body in "# nothing listed yet" "acme/payroll  # private"; do
  printf '%s\n' "$body" > "$XDG_CONFIG_HOME/remote-session/never-github"
  rs cloud p probe --model opus x
  [ "$rc" != 64 ] && grep -q 'no-such-host' <<<"$out" && ok "never-github '$body': on to the unreachable host (exit $rc)" || bad "never-github '$body': exit $rc: $out"
done
rm -f "$XDG_CONFIG_HOME/remote-session/never-github"

rs_summary
