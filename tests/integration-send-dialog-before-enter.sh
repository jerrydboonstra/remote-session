#!/usr/bin/env bash
# integration-send-dialog-before-enter.sh: a send to a busy session whose turn opens a permission prompt between the paste and the
# Enter sends no Enter (which would answer the prompt with its highlighted "1. Yes"): it fails with exit 5 and keeps <name>.pending,
# so a later send clears the text. It used to press Enter and print "queued (it was busy)". A fake claude (a copy of cat, named as
# claude's binary is, tty echo and line mode off, so each byte reaches cat as it comes) shows an empty box; once the paste's first
# byte has reached it, it redraws the screen as Claude Code 2.1.346 draws a permission prompt (tests/fixtures-dialog). In a
# throwaway tmux server in local mode. Runs offline, on Linux or a Mac. Usage: tests/integration-send-dialog-before-enter.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
here=${RS_BIN_DIR:-$root/bin}
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
st=$HOME/.local/state/remote-session
mkdir -p "$HOME/runs" "$st" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (see tests/integration-send-draft.sh for why it is a copy, and which cat)
rs_claude_copy cat "$t/cat/claude"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
b=\$(printf '─%.0s' \$(seq 1 40))
printf '%s\n❯ \n%s\n  ⏸ manual mode on\n' "\$b" "\$b"
stty -echo -icanon min 1
g="$t/got.\$(basename "\$PWD")"
( for _ in \$(seq 1 300); do [ -s "\$g" ] && break; sleep 0.05; done   # poll
  printf '\033[2J\033[H'; cat "$root/tests/fixtures-dialog/permission-2.1.346.screen" ) &
exec "$t/cat/claude" > "\$g"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }

echo "== a permission prompt opens between the paste and the Enter"
rs start perm perm --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
echo "$(date +%s) PreToolUse" >> "$st/perm.events"   # busy: a turn is running
rs send perm "go on"
[ "$rc" = 5 ] && grep -q 'no Enter was sent' <<<"$out" && ok "the send fails, exit 5, no-Enter line" || bad "send: exit $rc: $out"
grep -q 'queued' <<<"$out" && bad "it still says queued: $out" || ok "it does not say queued"
sleep 0.5   # hold: no Enter must reach the fake; there is no state to poll for
grep -q 'go on' "$t/got.perm" && ok "the paste reached the fake" || bad "the paste never reached the fake"
[ "$(tr -cd '\r\n' < "$t/got.perm" | wc -c | tr -d ' ')" = 0 ] && ok "no Enter reached the fake" || bad "an Enter reached the fake (it would answer the prompt)"
[ "$(cat "$st/perm.pending" 2>/dev/null)" = "go on" ] && ok "perm.pending keeps the text for the next send" || bad "perm.pending is missing or wrong"
rs stop perm >/dev/null

rs_summary
