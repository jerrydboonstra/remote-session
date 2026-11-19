#!/usr/bin/env bash
# integration-wait-pane.sh: rs_wait_pane [-L socket] <target> <regex> [cap] (tests/lib/common.sh) waits until a tmux pane's
# capture matches an extended regex (grep -E), polling every 0.1 seconds up to a cap in seconds (default 10). It returns 0 as
# soon as the pane shows it. When the cap runs out it prints a FAIL line naming the pattern and the last capture, records
# the failure, and returns 1. The file form is unit-wait.sh. Starts its own tmux server under its own TMUX_TMPDIR, and
# touches no other: it unsets TMUX, so a run inside a tmux session never reaches that session's server (integration-outer-tmux-safe.sh). Usage: tests/integration-wait-pane.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
rs_tmpdir tmux
unset TMUX

echo "== a pane that already shows the text"
tmux new-session -d -s now -x 100 -y 20 "printf 'READY-NOW\n'; exec sleep 600"
rs_wait_pane =now: 'READY-[N]OW' 5 && ok "it returns 0"

echo "== a pane that draws the text later"
tmux new-session -d -s late -x 100 -y 20 "sleep 0.5; printf 'READY-LATE\n'; exec sleep 600"   # hold: the text is drawn after a delay the wait must cover
start=$SECONDS
rs_wait_pane =late: 'READY-LATE' 5 && ok "it returns 0 once the text shows"
[ $((SECONDS - start)) -le 3 ] && ok "and does not wait out the cap" || bad "it took $((SECONDS - start)) seconds for text drawn in 0.5"

echo "== a pane that never shows it"
tmux new-session -d -s never -x 100 -y 20 "printf 'SOMETHING-ELSE\n'; exec sleep 600"
start=$SECONDS
out=$(rs_wait_pane =never: 'NO-SUCH-TEXT' 1); rc=$?
elapsed=$((SECONDS - start))
[ "$rc" = 1 ] && ok "it returns 1" || bad "it returned $rc"
[ "$elapsed" -le 4 ] && ok "within its cap (took $elapsed seconds for a cap of 1)" || bad "it took $elapsed seconds for a cap of 1"
grep -q 'FAIL' <<<"$out" && grep -q 'NO-SUCH-TEXT' <<<"$out" && ok "and prints a FAIL line naming the pattern" || bad "the output does not name the pattern: $out"
grep -q 'SOMETHING-ELSE' <<<"$out" && ok "and the last capture" || bad "the output does not show the last capture: $out"
( before=$fail; rs_wait_pane =never: 'NO-SUCH-TEXT' 1 >/dev/null; [ "$fail" = $((before + 1)) ] ) && ok "a timeout is recorded in the fail count" || bad "a timeout left the fail count at zero"

echo "== a pane on a named socket"
tmux -L other new-session -d -s sock -x 100 -y 20 "printf 'ON-OTHER-SOCKET\n'; exec sleep 600"
rs_wait_pane -L other =sock: 'ON-OTHER-SOCKET' 5 && ok "-L reads that server"
rs_tmux_end other

echo "== a non-ASCII pattern, with no UTF-8 locale"
# a pattern with a non-ASCII character, in a caller with no UTF-8 locale (tmux 3.6 reads the pane text the same with or without -u;
# unit-wait.sh pins the flag in the helper)
export LC_ALL=C LANG=C; unset LC_CTYPE
tmux -u -L utf new-session -d -s utf -x 100 -y 20 "printf '❯ ready\n'; exec sleep 600"
rs_wait_pane -L utf =utf: '❯ ready' 5 && ok "it sees a ❯ the pane drew"
rs_tmux_end utf

echo "== a pane that does not exist"
out=$(rs_wait_pane =missing: 'X' 1); rc=$?
[ "$rc" = 1 ] && grep -q 'missing' <<<"$out" && ok "it fails naming the target" || bad "a missing pane gave rc $rc: $out"

rs_summary
