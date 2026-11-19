#!/usr/bin/env bash
# integration-start-enter-lost.sh: a start with a prompt whose first Enter is lost (a <name>.drop-enter file makes remote-session skip it
# once, as tests/live.sh does for a send) sends the Enter again when the text is still in the box and no prompt event came, so
# the prompt reaches the session once. (A send keeps its "Enter was lost" error; tests/live.sh checks that.) A fake claude (a copy of cat, named as
# claude's binary is) in a throwaway tmux server in local mode; this script writes the prompt event itself, once the text
# arrives. Runs offline, on Linux or a Mac. Usage: tests/integration-start-enter-lost.sh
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
box="❯ Reply with the word ONE."; [ "\$(basename "\$PWD")" != pasted ] || box="❯ [Pasted text #1 +3 lines]"
printf '%s\n%s\n%s\n  ⏸ manual mode on\n' "\$b" "\$box" "\$b"
exec "$t/cat/claude" > "$t/got.\$(basename "\$PWD")"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# after <name> [<line> [<event> <first>]]: once <line> has reached the fake claude (cat hands it on at a line end; the default
# is any text), append the prompt event. With <event>, that event is appended first, as soon as <first> has arrived: a hook
# event that lands while the start's paste waits
after() {
  local n=$1 pat=${2:-.} early=${3:-} first=${4:-.}
  ( if [ -n "$early" ]; then
      for _ in $(seq 1 200); do grep -q "$first" "$t/got.$n" 2>/dev/null && break; sleep 0.1; done   # poll
      echo "$(date +%s) $early" >> "$HOME/.local/state/remote-session/$n.events"
    fi
    for _ in $(seq 1 200); do grep -q "$pat" "$t/got.$n" 2>/dev/null && break; sleep 0.1; done   # poll
    echo "$(date +%s) UserPromptSubmit" >> "$HOME/.local/state/remote-session/$n.events" ) &
}

echo "== a start whose prompt loses its first Enter"
touch "$HOME/.local/state/remote-session/lost.drop-enter"
after lost
rs start lost lost --mode default --no-remote-control "Reply with the word ONE."
[ "$rc" = 0 ] && grep -q 'sent the prompt' <<<"$out" && ok "the start delivered its prompt, exit 0" || bad "start: exit $rc: $out"
[ "$(grep -c 'Reply with the word ONE' "$t/got.lost" 2>/dev/null)" = 1 ] && ok "the prompt reached the session once" || bad "the session got: $(cat "$t/got.lost" 2>/dev/null)"
[ "$(wc -l < "$t/got.lost" | tr -d ' ')" = 1 ] && ok "exactly one Enter reached it (the first was dropped, the retry sent one)" || bad "Enters seen: $(wc -l < "$t/got.lost" | tr -d ' ')"
[ ! -e "$HOME/.local/state/remote-session/lost.drop-enter" ] && ok "the Enter was the one dropped" || bad "the drop-enter marker is still there"
rs stop lost >/dev/null

echo "== control: a start whose Enter lands sends no second one"
after fine
rs start fine fine --mode default --no-remote-control "Reply with the word ONE."
[ "$rc" = 0 ] && grep -q 'sent the prompt' <<<"$out" && ok "the start delivered its prompt, exit 0" || bad "start: exit $rc: $out"
sleep 3   # hold: no second Enter may arrive; the test shows an absence
[ "$(wc -l < "$t/got.fine" | tr -d ' ')" = 1 ] && ok "exactly one Enter reached it: the retry did not fire" || bad "Enters seen: $(wc -l < "$t/got.fine" | tr -d ' ')"
rs stop fine >/dev/null

echo "== the same, for a long prompt Claude shows as a [Pasted text] placeholder"
touch "$HOME/.local/state/remote-session/pasted.drop-enter"
# a multi-line paste reaches cat as lines on its own (each LF is a CR in the tty); only an Enter delivers the last line, so the
# prompt event waits for it, and a SessionStart lands first, to reach the branch of paste that sees events and no prompt
after pasted "fourth line" SessionStart "first line of the brief"
rs start pasted pasted --mode default --no-remote-control "$(printf 'first line of the brief\nsecond line\nthird line\nfourth line')"
[ "$rc" = 0 ] && grep -q 'sent the prompt' <<<"$out" && ok "the start delivered a placeholder prompt, exit 0" || bad "start: exit $rc: $out"
[ "$(grep -c 'fourth line' "$t/got.pasted" 2>/dev/null)" = 1 ] && ok "the long prompt's last line, which only an Enter delivers, reached the session once" || bad "the session got: $(cat "$t/got.pasted" 2>/dev/null)"
rs stop pasted >/dev/null

rs_summary
