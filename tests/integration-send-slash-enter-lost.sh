#!/usr/bin/env bash
# integration-send-slash-enter-lost.sh: a send of a slash command to an idle session whose Enter is pressed but lost fails with the
# "Enter was lost" line (exit 5) and keeps <name>.pending, so the next send clears the text; it used to print "sent (a slash
# command…)", exit 0 and remove the record. A slash command whose Enter lands still exits 0 with that line and no record left.
# A fake claude (a copy of cat, named as claude's binary is, tty echo off) shows an empty box; once cat has been handed the line,
# the "lost" session redraws its box still holding the command, and the "landed" one an empty box. In a throwaway tmux server in
# local mode. Runs offline, on Linux or a Mac. Usage: tests/integration-send-slash-enter-lost.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=${RS_BIN_DIR:-$(cd "$(dirname "$0")/.." && pwd)/bin}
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
stty -echo
n=\$(basename "\$PWD") box="❯ "; [ "\$n" != lost ] || box="❯ /compact"
g="$t/got.\$n"
( for _ in \$(seq 1 300); do [ -s "\$g" ] && break; sleep 0.1; done   # poll
  printf '\033[2J\033[H%s\n%s\n%s\n  ⏸ manual mode on\n' "\$b" "\$box" "\$b" ) &
exec "$t/cat/claude" > "\$g"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }

echo "== a slash command whose Enter is lost"
rs start lost lost --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
rs send lost /compact
[ "$rc" = 5 ] && grep -q 'the Enter was lost' <<<"$out" && ok "the send fails, exit 5, enter-lost line" || bad "send: exit $rc: $out"
grep -q 'sent (a slash command' <<<"$out" && bad "it still says sent: $out" || ok "it does not say sent"
[ "$(cat "$st/lost.pending" 2>/dev/null)" = /compact ] && ok "lost.pending keeps the command for the next send" || bad "lost.pending is missing or wrong"
rs stop lost >/dev/null

echo "== a slash command whose Enter lands"
rs start landed landed --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
rs send landed /compact
[ "$rc" = 0 ] && grep -q 'sent (a slash command' <<<"$out" && ok "the send exits 0 with the slash-command line" || bad "send: exit $rc: $out"
[ ! -e "$st/landed.pending" ] && ok "no landed.pending left" || bad "landed.pending was left"
rs stop landed >/dev/null

rs_summary
