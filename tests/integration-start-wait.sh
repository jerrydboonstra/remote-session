#!/usr/bin/env bash
# integration-start-wait.sh: start's wait for claude's prompt. It lasts REMOTE_SESSION_START_WAIT seconds (a whole number from 10
# to 900, default 180; any other value is a usage error, exit 64, before any tmux session is made), and holds only while claude is
# alive: a claude that exits during the wait fails the start at once (exit 5), not at the wait's end. When the wait runs out, the
# failure line names the wait, which sign was missing (the SessionStart event, the ❯ prompt, or both), the last event and the host's
# load average. The fake claude is a copy of bash named claude (rs_claude_copy), so the process table shows claude while it runs;
# a fake ssh runs the host-side script here, in a throwaway tmux server (TMUX_TMPDIR, its own HOME). The default-wait case holds
# its SessionStart for 70 s, past the old fixed 60 s, so this test takes about 90 s.
# Runs offline. Usage: tests/integration-start-wait.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_START_WAIT; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin" "$t/real"
# the session's login shell (bash -l) must still find the fake claude
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_fake_ssh
chmod +x "$t/bin/ssh"
rs_claude_copy bashcopy "$t/real/claude"
# the fake's behaviour, read from $t/how at launch: late <s> (prompt at once, SessionStart after <s> seconds), never (prompt, no
# event), exit <s> (no prompt, exits after <s> seconds)
cat > "$t/fake.sh" <<EOS
case "\${1:-}" in
  --version) echo "9.9.9 (fake)"; exit 0 ;;
  auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit 0 ;;
esac
read -r how n < "$t/how"
case \$how in
  late) printf '❯ \n\n  ⏸ manual mode on\n'
        sleep "\$n"   # hold: the SessionStart that comes late is what this test is about
        echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS" ;;
  never) printf '❯ \n\n  ⏸ manual mode on\n' ;;
  exit) sleep "\$n"   # hold: claude dies a few seconds into the wait
        date +%s > "$t/exited"; echo "fake claude: giving up"; exit 1 ;;
esac
sleep 600   # hold: keeps the fake, named claude, alive as a session
EOS
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake.sh"
rs() { "$here/remote-session" "$@" 2>&1; }
gone() { ! tmux has-session -t "=rs-$1" 2>/dev/null; }

echo "== a SessionStart 70 s late, with the prompt up at once: the default wait outlasts it"
echo "late 70" > "$t/how"
s0=$(date +%s); out=$(rs start late run --mode default --no-remote-control); rc=$?; took=$(( $(date +%s) - s0 ))
[ "$rc" = 0 ] && grep -q '^started late in ' <<<"$out" && ok "it starts" || bad "start: exit $rc after ${took}s: $out"
[ "$took" -ge 70 ] && ok "after ${took}s, past the old fixed 60 s" || bad "took ${took}s: the SessionStart wasn't 70 s late"
rs stop late >/dev/null

echo "== REMOTE_SESSION_START_WAIT=12 and no SessionStart: exit 5 after about 12 s, naming what was missing"
echo "never 0" > "$t/how"
s0=$(date +%s); out=$(REMOTE_SESSION_START_WAIT=12 rs start never run --mode default --no-remote-control); rc=$?; took=$(( $(date +%s) - s0 ))
[ "$rc" = 5 ] && ok "exit 5" || bad "exit $rc after ${took}s: $out"
[ "$took" -ge 11 ] && [ "$took" -le 30 ] && ok "after ${took}s, about the 12 s asked" || bad "took ${took}s, not about 12"
line=$(grep "didn't reach its prompt" <<<"$out")
grep -q 'in 12s' <<<"$line" && ok "the failure line names the 12 s wait" || bad "no 12 s wait named: $out"
grep -q 'SessionStart' <<<"$line" && ok "it names the missing SessionStart event" || bad "no SessionStart named: $out"
grep -qE 'load average: [0-9]' <<<"$line" && ok "it names the host's load average" || bad "no load average: $out"
grep -q 'last event: none' <<<"$line" && ok "it names the last event seen (none)" || bad "no last event: $out"
gone never && ok "the session is stopped" || bad "rs-never is still running"

echo "== claude exits 3 s into the wait: the start fails then, not at the wait's end"
echo "exit 3" > "$t/how"
s0=$(date +%s); out=$(REMOTE_SESSION_START_WAIT=60 rs start quits run --mode default --no-remote-control); rc=$?; took=$(( $(date +%s) - s0 ))
[ "$rc" = 5 ] && grep -q 'claude exited' <<<"$out" && ok "exit 5, claude exited" || bad "exit $rc: $out"
# timed from the fake's exit, so the start's own setup under load doesn't count
if [ -f "$t/exited" ]; then after=$(( $(date +%s) - $(cat "$t/exited") ))
  [ "$after" -le 5 ] && ok "${after}s after claude exited (${took}s in all), not the 60 s wait" || bad "${after}s after claude exited (${took}s in all)"
else bad "the fake never exited"; fi
gone quits && ok "the session is stopped" || bad "rs-quits is still running"

echo "== a bad REMOTE_SESSION_START_WAIT: exit 64 naming it, and no tmux session"
echo "late 0" > "$t/how"   # a start that went ahead would succeed at once, so a missing check fails fast
for v in abc 5 901 1.5; do
  out=$(REMOTE_SESSION_START_WAIT=$v rs start bad run --mode default --no-remote-control); rc=$?
  [ "$rc" = 64 ] && grep -q 'REMOTE_SESSION_START_WAIT' <<<"$out" && ok "$v: exit 64, names the variable" || bad "$v: exit $rc: $out"
  gone bad && ok "$v: no tmux session made" || { bad "$v: rs-bad was made"; rs stop bad >/dev/null; }
done
echo "== the edges, 10 and 900, are taken"
for v in 10 900; do
  out=$(REMOTE_SESSION_START_WAIT=$v rs start edge run --mode default --no-remote-control); rc=$?
  [ "$rc" = 0 ] && ok "$v: it starts" || bad "$v: exit $rc: $out"
  rs stop edge >/dev/null
done

rs_summary
