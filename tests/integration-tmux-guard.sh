#!/usr/bin/env bash
# integration-tmux-guard.sh: stop leaves alone a session it didn't start: it refuses rs-<name> when there is no events
# file, and tmux's prefix match never makes it end rs-<name>-b. A throwaway server (TMUX_TMPDIR). Runs offline. tm()'s own
# refusals and the static checks of the host-side script are in unit-tm-guard.sh.
# Usage: tests/integration-tmux-guard.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
t=$(cd "$(mktemp -d)" && pwd -P)
# the throwaway server first, so the trap can only ever end that one
unset TMUX REMOTE_SESSION_TMUX_SOCKET XDG_CONFIG_HOME
# rs_tmux_dir first: it drops a caller's REMOTE_SESSION_* settings, so the ones this test needs are set after it
rs_tmux_dir; export HOME=$t/home REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/work
mkdir -p "$HOME/.local/state/remote-session" "$t/work"
trap 'rs_tmux_end; rm -rf "$t"' EXIT
echo "== stop leaves alone a session it didn't start"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux"; exit 2; }
tmux new-session -d -s rs-own "sleep 600"
out=$("$RS" stop own 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q "rs-own wasn't started by remote-session" <<<"$out" && tmux has-session -t =rs-own 2>/dev/null \
  && ok "stop refuses rs-own, which has no events file (5), and it keeps running" || bad "stop own: exit $rc: $out"
# tmux's prefix match: w1 ran once (its events file is left), rs-w1-b runs, rs-w1 doesn't
: > "$HOME/.local/state/remote-session/w1.events"; tmux new-session -d -s rs-w1-b "sleep 600"
out=$("$RS" stop w1 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q 'w1 was not running' <<<"$out" && tmux has-session -t =rs-w1-b 2>/dev/null \
  && ok "stop w1 with only rs-w1-b running says w1 wasn't running, and rs-w1-b keeps running" || bad "stop w1 beside rs-w1-b: exit $rc: $out"
out=$("$RS" stop nothere 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q 'nothere was not running' <<<"$out" && ok "stop of a name with no session says it wasn't running" || bad "stop nothere: exit $rc: $out"

rs_summary
