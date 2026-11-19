#!/usr/bin/env bash
# integration-outer-tmux-safe.sh: a test run inside a tmux session leaves that session's server alive. A release run runs
# `make release` in a detached tmux session, so TMUX points at that server; integration-wait-pane.sh's EXIT trap runs
# `tmux kill-server`, which killed it. Here an outer server on a private socket stands in for a release run's. The test runs
# integration-wait-pane.sh with TMUX pointing at it, then checks the outer server still answers. A second check: rs_tmpdir tmux
# leaves TMUX empty in its caller. Starts only throwaway tmux servers (its own socket under its own temp dir).
# Runs offline. Usage: tests/integration-outer-tmux-safe.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
rs_tmpdir
unset TMUX; rs_tmux_dir
trap 'tmux -S "$t/outer" kill-server 2>/dev/null; rm -rf "$t"' EXIT

echo "== an outer tmux server survives integration-wait-pane.sh run with TMUX pointing at it"
tmux -S "$t/outer" new-session -d -s outer -x 80 -y 20 "exec sleep 600"
pid=$(tmux -S "$t/outer" display-message -p -t outer '#{pid}')
[ -n "$pid" ] && tmux -S "$t/outer" has-session -t outer 2>/dev/null && ok "the outer server is up" || bad "the outer server did not start"
TMUX="$t/outer,$pid,0" bash "$here/integration-wait-pane.sh" > "$t/inner.out" 2>&1
inner=$?
tmux -S "$t/outer" has-session -t outer 2>/dev/null && ok "the outer server is still alive after the test" || bad "the outer server is gone after the test"
[ "$inner" = 0 ] && ok "and the test itself passed (exit $inner)" || bad "integration-wait-pane.sh exited $inner: $(tail -3 "$t/inner.out" | tr '\n' '|')"

echo "== rs_tmpdir tmux leaves TMUX empty in its caller"
got=$( (TMUX="$t/outer,$pid,0"; rs_tmpdir tmux; echo "[${TMUX:-}]") 2>&1 | tail -1)
[ "$got" = "[]" ] && ok "TMUX is empty after rs_tmpdir tmux" || bad "TMUX after rs_tmpdir tmux: $got"

rs_summary
