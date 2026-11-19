#!/usr/bin/env bash
# integration-send-late-event.sh: send says "queued (it was busy)" only when a hook event shows a turn running (a tool, a permission
# prompt, a turn's end) lands without the message's own prompt event. A late SessionStart or SessionEnd, which any idle
# session can fire, leaves the wait going, and the message is reported "sent" once its prompt event comes. A fake claude (a
# copy of cat, named as claude's binary is) in a throwaway tmux server in local mode; this script writes the hook events
# itself, after the text arrives. Runs offline, on Linux or a Mac. Usage: tests/integration-send-late-event.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (see tests/integration-send-draft.sh for why it is a copy, and which cat)
rs_claude_copy cat "$t/cat/claude"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
b=\$(printf '─%.0s' \$(seq 1 40))
printf '%s\n%s\n%s\n  ⏸ manual mode on\n' "\$b" "❯ " "\$b"
exec "$t/cat/claude" > "$t/got.\$(basename "\$PWD")"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# after <name> <events...>: once the text has reached the fake claude, append the events one by one, a second apart. The
# last is the one that ends the wait either way
after() {
  local n=$1; shift
  ( for _ in $(seq 1 400); do [ -s "$t/got.$n" ] && break; sleep 0.1; done   # poll
    for e in "$@"; do echo "$(date +%s) $e" >> "$HOME/.local/state/remote-session/$n.events"; sleep 1; done ) &   # hold: the fake spaces its events a second apart; that is the setup
}

echo "== a late SessionStart, then the prompt event: the message went in as a turn"
rs start late late --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
after late SessionStart UserPromptSubmit
rs send late "Reply with the word ONE."
[ "$rc" = 0 ] && [ "$out" = sent ] && ok "sent, not queued, though a SessionStart landed first" || bad "late SessionStart: exit $rc: $out"
[ "$(grep -c 'Reply with the word ONE' "$t/got.late" 2>/dev/null)" = 1 ] && ok "the message reached the session once" || bad "the session got: $(cat "$t/got.late" 2>/dev/null)"
rs stop late >/dev/null

echo "== a late SessionEnd and SessionStart (a /clear), then the prompt event"
rs start clear clear --mode default --no-remote-control
after clear SessionEnd SessionStart UserPromptSubmit
rs send clear "Reply with the word TWO."
[ "$rc" = 0 ] && [ "$out" = sent ] && ok "sent after a SessionEnd and a SessionStart" || bad "late SessionEnd: exit $rc: $out"
[ "$(grep -c 'Reply with the word TWO' "$t/got.clear" 2>/dev/null)" = 1 ] && ok "the message reached the session once" || bad "the session got: $(cat "$t/got.clear" 2>/dev/null)"
rs stop clear >/dev/null

echo "== a tool event and no prompt event: the session was mid-turn, so it is queued"
for e in PreToolUse PostToolUse Stop Permission; do
  n=busy$(tr 'A-Z' 'a-z' <<<"$e")
  rs start "$n" "$n" --mode default --no-remote-control
  after "$n" "$e"
  rs send "$n" "Reply with the word THREE."
  [ "$rc" = 0 ] && grep -q '^queued' <<<"$out" && ok "$e first: queued (it was busy)" || bad "$e first: exit $rc: $out"
  rs stop "$n" >/dev/null
done

rs_summary
