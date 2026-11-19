#!/usr/bin/env bash
# tests/live/clear.sh: a live run of `remote-session clear` against a real Claude Code session, in local mode on the host it
# runs on (a host with a logged-in claude: bash plugins/remote-session/tests/live/clear.sh). Not a module:
# it needs a logged-in claude, and it sits outside tests/*.sh, which make test and tools/test-parallel read. Starts a
# session, types a draft with tmux (no Enter), and checks: an empty box, typed, clear too new, clear after 5 seconds, a
# changed draft restarting the clock, send still refusing over a draft. Waits a few seconds in all.
# Usage: tests/live/clear.sh [<plugin dir>]   (default: the plugin this script sits in)
set -uo pipefail
P=${1:-$(cd "$(dirname "$0")/../.." && pwd)}; RS=$P/bin/remote-session
export REMOTE_SESSION_HOST=local
unset TMUX REMOTE_SESSION_TMUX_SOCKET
name=clr$$; dir=$HOME/runs/rsclear-$$; mkdir -p "$dir"
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; }
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }
cleanup() { "$RS" stop "$name" >/dev/null 2>&1; rm -rf "$dir"; }
trap cleanup EXIT
echo "version: $("$RS" --version)"; claude --version 2>&1 | head -1
rs start "$name" "$dir" --mode default --model haiku --no-remote-control
[ "$rc" = 0 ] && ok "start: $out" || { bad "start: exit $rc: $out"; echo "$pass passed, $fail failed"; exit 1; }
for i in $(seq 1 90); do rs idle "$name"; [ "$rc" = 0 ] && break; sleep 1; done   # poll: the session's first prompt
[ "$rc" = 0 ] && ok "the session is idle with an empty box" || { bad "never idle: exit $rc: $out"; exit 1; }
rs clear "$name" --older-than 5
[ "$rc" = 0 ] && [ "$out" = "nothing to clear" ] && ok "an empty box: nothing to clear (exit 0)" || bad "empty: exit $rc: $out"
tmux send-keys -t "=rs-$name:" -l 'a stale draft the owner left behind'
for i in $(seq 1 20); do rs idle "$name"; [ "$rc" = 6 ] && break; sleep 0.5; done   # poll: the typed text to show
[ "$rc" = 6 ] && [ "$out" = typed ] && ok "idle says typed for the draft" || bad "idle: exit $rc: $out"
rs clear "$name" --older-than 5
[ "$rc" = 6 ] && grep -qE '^draft too new \([0-9]+s\)$' <<<"$out" && ! grep -q 'stale draft' <<<"$out" && ok "clear --older-than 5 at once: '$out', exit 6, the draft not printed" || bad "too new: exit $rc: $out"
rs screen "$name"; grep -q 'a stale draft' <<<"$out" && ok "the draft is still in the box" || bad "screen after too new: $out"
sleep 6   # hold: the draft must be 5 seconds old; there is no state to poll for
rs clear "$name" --older-than 5
[ "$rc" = 0 ] && grep -qE '^cleared 35 characters$' <<<"$out" && ! grep -q 'stale draft' <<<"$out" && ok "after 6 seconds: '$out', exit 0, the draft not printed" || bad "old: exit $rc: $out"
rs screen "$name"; ! grep -q 'a stale draft' <<<"$out" && ok "the box is empty" || bad "screen after clear: $out"
rs idle "$name"
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle says idle again" || bad "idle after clear: exit $rc: $out"
echo "== a draft that changes restarts the clock"
tmux send-keys -t "=rs-$name:" -l 'first words'
for i in $(seq 1 20); do rs idle "$name"; [ "$rc" = 6 ] && break; sleep 0.5; done   # poll
sleep 4   # hold: age the first draft, but not to 5 seconds
tmux send-keys -t "=rs-$name:" -l ' and then more words'
for i in $(seq 1 20); do rs idle "$name"; [ "$rc" = 6 ] && break; sleep 0.5; done   # poll
sleep 3   # hold: the first draft is now 7 seconds old, the changed one 3
rs clear "$name" --older-than 5
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && ok "the changed draft is too new though the first one is 7 seconds old: '$out'" || bad "changed: exit $rc: $out"
sleep 3   # hold: the changed draft is now 6 seconds old
rs clear "$name" --older-than 5
[ "$rc" = 0 ] && grep -q '^cleared ' <<<"$out" && ok "then it is old enough: '$out'" || bad "changed, later: exit $rc: $out"
echo "== a submitted draft's age does not carry to the same words typed again, with nothing watching in between"
tmux send-keys -t "=rs-$name:" -l 'Reply with the single word OK.'
for i in $(seq 1 20); do rs idle "$name"; [ "$rc" = 6 ] && break; sleep 0.5; done   # poll: idle notes the draft's first sight
sleep 4   # hold: the draft is older than the 3 seconds clear asks for below
tmux send-keys -t "=rs-$name:" Enter
sleep 25   # hold: a real turn runs and ends; nothing here calls idle, send or clear, so nothing watches the box
tmux send-keys -t "=rs-$name:" -l 'Reply with the single word OK.'
sleep 1   # hold: the same words show in the box again
rs clear "$name" --older-than 3
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && ok "the same words after a submitted turn are a new draft: '$out'" || bad "retyped after a turn: exit $rc: $out"
rs clear "$name" --older-than 0
[ "$rc" = 0 ] && grep -q '^cleared ' <<<"$out" && ok "cleared with --older-than 0: '$out'" || bad "clear after turn: exit $rc: $out"
echo "== send still refuses over a draft"
tmux send-keys -t "=rs-$name:" -l 'another draft'
rs send "$name" "Reply with the word NO."
[ "$rc" = 5 ] && grep -q 'has a draft in its prompt box' <<<"$out" && ok "send is refused over a draft (exit 5)" || bad "send: exit $rc: $out"
rs clear "$name" --older-than 0
[ "$rc" = 0 ] && grep -q '^cleared 13 characters$' <<<"$out" && ok "clear --older-than 0 empties it: '$out'" || bad "clear 0: exit $rc: $out"
echo; echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
