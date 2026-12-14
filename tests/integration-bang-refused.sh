#!/usr/bin/env bash
# integration-bang-refused.sh: send and start refuse text whose first non-space character is !, which Claude Code takes as
# its shell prefix: exit 64 and nothing typed. A ! later in the text, and a leading /, still go through. A fake claude (a
# copy of cat under claude's name) writes what it's given to a file, in a throwaway tmux server in local mode. Runs
# offline, on Linux or a Mac. Usage: tests/integration-bang-refused.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_claude_copy cat "$t/cat/claude"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/cat/claude" > "$t/got.\$(basename "\$PWD")"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# busy <name>: the hook log says a tool is running, so a send queues at once instead of waiting for a prompt event
busy() { echo "$(date +%s) PreToolUse" >> "$HOME/.local/state/remote-session/$1.events"; }
# got <dir> <text>: wait for the fake claude to have read <text> and the Enter after it
got() { local i; for i in $(seq 1 80); do [ "$(cat "$t/got.$1" 2>/dev/null)" = "$2" ] && return 0; sleep 0.25; done; return 1; }   # poll
refused() { [ "$rc" = 64 ] && grep -q 'may not start with "!"' <<<"$out"; }

bang="!touch $t/marker"
echo "== send"
rs start snd snd --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
for text in "$bang" "   $bang" $'\t'"$bang" $'\n \n'"$bang"; do
  busy snd
  rs send snd "$text"
  refused && ok "send refuses $(printf %q "$text")" || bad "send $(printf %q "$text"): exit $rc: $out"
  busy snd
  rs send snd - <<<"$text"
  refused && ok "send - refuses $(printf %q "$text")" || bad "send - $(printf %q "$text"): exit $rc: $out"
done
busy snd
rs send snd "say hello! and stop"
[ "$rc" = 0 ] && ok "a ! later in the text goes through" || bad "later !: exit $rc: $out"
# the first thing claude reads is this text, so none of the refused ones was typed
got snd "say hello! and stop" && ok "and nothing refused was typed" || bad "claude read: $(cat -v "$t/got.snd" 2>/dev/null | head -5)"
busy snd
rs send snd /compact
[ "$rc" = 0 ] && got snd $'say hello! and stop\n/compact' && ok "a leading / goes through" || bad "/compact: exit $rc: $out"
echo "$(date +%s) Stop" >> "$HOME/.local/state/remote-session/snd.events"
rs stop snd

echo "== start"
rs start st1 st1 --mode default --no-remote-control "$bang"
refused && ok "start refuses a leading !" || bad "start: exit $rc: $out"
rs start st2 st2 --mode default --no-remote-control - <<<"   $bang"
refused && ok "start - refuses a ! after spaces" || bad "start -: exit $rc: $out"
rs list
! grep -qE 'st1|st2' <<<"$out" && [ ! -e "$t/got.st1" ] && [ ! -e "$t/got.st2" ] && ok "and starts nothing" \
  || bad "something started: $out"
rs stop st1; rs stop st2
rs_summary
