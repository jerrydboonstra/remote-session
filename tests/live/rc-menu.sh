#!/usr/bin/env bash
# tests/live/rc-menu.sh: a live run of idle and send against a real Claude Code session left in the /remote-control menu, in local
# mode on the host it runs on (a host with a logged-in claude: bash plugins/remote-session/tests/live/rc-menu.sh).
# Not a module: it needs a logged-in claude and a Remote Control login, and it sits outside tests/*.sh. Starts a session, switches
# Remote Control on with `rc`, opens the menu with /remote-control, and checks: idle says dialog (exit 9), send is refused (exit 9)
# and nothing is typed into the menu, and after Escape idle says idle. Waits a few seconds in all.
# Usage: tests/live/rc-menu.sh [<plugin dir>]   (default: the plugin this script sits in)
set -uo pipefail
P=${1:-$(cd "$(dirname "$0")/../.." && pwd)}; RS=$P/bin/remote-session
export REMOTE_SESSION_HOST=local
unset TMUX REMOTE_SESSION_TMUX_SOCKET
name=rcm$$; dir=$HOME/runs/rsrcmenu-$$; mkdir -p "$dir"
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; "$RS" screen "$name" --lines 30 2>/dev/null | sed 's/^/    screen | /'; }
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }
cleanup() { "$RS" stop "$name" >/dev/null 2>&1; rm -rf "$dir"; }
trap cleanup EXIT
echo "version: $("$RS" --version)"; claude --version 2>&1 | head -1
rs start "$name" "$dir" --mode default --model haiku --no-remote-control
[ "$rc" = 0 ] && ok "start: $out" || { bad "start: exit $rc: $out"; echo "$pass passed, $fail failed"; exit 1; }
for i in $(seq 1 90); do rs idle "$name"; [ "$rc" = 0 ] && break; sleep 1; done   # poll: the session's first prompt
[ "$rc" = 0 ] && ok "the session is idle with an empty box" || { bad "never idle: exit $rc: $out"; exit 1; }
rs rc "$name" on --title rcmenu-live
[ "$rc" = 0 ] && ok "Remote Control switched on: $out" || { bad "rc on: exit $rc: $out"; exit 1; }
tmux send-keys -t "=rs-$name:" -l '/remote-control'; sleep 1  # hold: the pasted text must show in the box before Enter
tmux send-keys -t "=rs-$name:" Enter
for i in $(seq 1 40); do "$RS" screen "$name" --lines 30 2>/dev/null | grep -q 'Esc to continue' && break; sleep 0.5; done   # poll: the menu to draw
"$RS" screen "$name" --lines 30 2>/dev/null | grep -q 'Disconnect this session' && ok "the /remote-control menu is up" || { bad "no menu on the screen"; exit 1; }
rs idle "$name"
[ "$rc" = 9 ] && [ "$out" = dialog ] && ok "idle says dialog (exit 9) with the menu up" || bad "idle: exit $rc: $out"
rs send "$name" "Reply with the word NOPE."
[ "$rc" = 9 ] && grep -q 'has a dialog open' <<<"$out" && ok "send is refused (exit 9): $out" || bad "send: exit $rc: $out"
"$RS" screen "$name" --lines 30 2>/dev/null | grep -q NOPE && bad "the text reached the screen" || ok "nothing was typed into the menu"
tmux send-keys -t "=rs-$name:" Escape
for i in $(seq 1 40); do rs idle "$name"; [ "$rc" = 0 ] && break; sleep 0.5; done   # poll: the menu to close
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "after Escape idle says idle (exit 0)" || bad "idle after Escape: exit $rc: $out"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
