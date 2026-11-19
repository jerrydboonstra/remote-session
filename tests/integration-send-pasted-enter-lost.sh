#!/usr/bin/env bash
# integration-send-pasted-enter-lost.sh: a send whose Enter is lost behind Claude's "[Pasted text" placeholder fails with
# the "Enter was lost" line (exit 5), on the busy path and on the event path, where it used to queue and exit 0 because
# box_is saw a placeholder, not the message. A <name>.drop-enter file makes remote-session skip its Enter once, so the text
# stays in the box. A fake claude (a copy of cat, named as claude's binary is, tty echo off) shows an empty box, then a box
# holding the placeholder once it has been handed the first line. In a throwaway tmux
# server in local mode. Runs offline, on Linux or a Mac. Usage: tests/integration-send-pasted-enter-lost.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=${RS_BIN_DIR:-$(cd "$(dirname "$0")/.." && pwd)/bin}
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (see tests/integration-send-draft.sh for why it is a copy, and which cat)
rs_claude_copy cat "$t/cat/claude"
# the fake claude: an empty prompt box, then cat. A watcher redraws the screen with the placeholder box once cat has been
# handed the first line, as Claude does for a long paste. Echo is off, so the pasted text itself isn't drawn.
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
b=\$(printf '─%.0s' \$(seq 1 40))
printf '%s\n❯ \n%s\n  ⏸ manual mode on\n' "\$b" "\$b"
stty -echo
g="$t/got.\$(basename "\$PWD")"
( for _ in \$(seq 1 300); do [ -s "\$g" ] && break; sleep 0.1; done   # poll
  printf '\033[2J\033[H%s\n❯ [Pasted text #1 +3 lines]\n%s\n  ⏸ manual mode on\n' "\$b" "\$b" ) &
exec "$t/cat/claude" > "\$g"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
ev() { echo "$(date +%s) $2" >> "$HOME/.local/state/remote-session/$1.events"; }
msg=$(printf 'first line of the brief\nsecond line\nthird line\nfourth line')

echo "== busy path: a PreToolUse before the send"
rs start busyp busyp --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
ev busyp PreToolUse
touch "$HOME/.local/state/remote-session/busyp.drop-enter"
rs send busyp "$msg"
[ "$rc" = 5 ] && grep -q 'the Enter was lost' <<<"$out" && ok "the send fails, exit 5, enter-lost line" || bad "send: exit $rc: $out"
rs stop busyp >/dev/null

echo "== event path: a PreToolUse arrives after the send starts"
rs start evp evp --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
touch "$HOME/.local/state/remote-session/evp.drop-enter"
( for _ in $(seq 1 100); do tmux capture-pane -p -t "=rs-evp:" 2>/dev/null | grep -q 'Pasted text' && break; sleep 0.1; done   # poll
  ev evp PreToolUse ) &
rs send evp "$msg"
wait
[ "$rc" = 5 ] && grep -q 'the Enter was lost' <<<"$out" && ok "the send fails, exit 5, enter-lost line" || bad "send: exit $rc: $out"
rs stop evp >/dev/null

rs_summary
