#!/usr/bin/env bash
# unit-pending-mode.sh: paste_prompt keeps the message's text in <name>.pending with mode 600, as the .draft and .rc records are kept,
# under a umask of 022, both when it makes the record and when an older one (mode 644) is there already. It runs the real
# paste_prompt with tmux, the lock, the screen and the clock stubbed: the Enter is dropped (the <name>.drop-enter hook) and the box
# still holds the text, so the send fails with the record kept. No tmux, ssh or claude; bash 3.2 compatible.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/lib/host-2-screen.sh"
rs_tmpdir
umask 022
STATE=$t/state S=rs-demo EV=$t/state/demo.events; mkdir -p "$STATE"; : > "$EV"
msg='a private message'
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
fail() { echo "remote-session: $*" >&2; exit 5; }
start_left() { :; }
type_lock() { :; }; type_unlock() { :; }; busy_typing() { exit 1; }
state() { echo idle; }; events() { echo 0; }; put() { :; }; tm() { :; }; sleep() { :; }
input_text() { printf '%s\n' "$msg"; }; claude_suspended() { return 1; }

for case in new older; do
  rm -f "$STATE/demo.pending"
  [ "$case" = new ] || { printf 'old text' > "$STATE/demo.pending"; chmod 644 "$STATE/demo.pending"; }
  : > "$STATE/demo.drop-enter"
  out=$( paste_prompt "$msg" 2>&1 ); rc=$?
  [ "$rc" = 5 ] && [[ $out == *'the Enter was lost'* ]] && ok "$case: the dropped Enter fails the send, exit 5" || bad "$case: exit $rc: $out"
  [ "$(cat "$STATE/demo.pending" 2>/dev/null)" = "$msg" ] && ok "$case: demo.pending holds the message" || bad "$case: demo.pending is missing or wrong"
  m=$(mode "$STATE/demo.pending" 2>/dev/null)
  [ "$m" = 600 ] && ok "$case: demo.pending is mode 600" || bad "$case: demo.pending is mode $m"
  left=$(ls "$STATE" | grep -c '^demo\.pending\.')
  [ "$left" = 0 ] && ok "$case: no temporary record left" || bad "$case: $left temporary records left"
done
rs_summary
