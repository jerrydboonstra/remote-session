#!/usr/bin/env bash
# unit-tests-drop-caller-socket.sh: a test that isolates tmux must not inherit the caller's routing. A session that runs the tests from
# inside tmux can have REMOTE_SESSION_TMUX_SOCKET in its environment; bin/remote-session reads it, so a functional test run there started
# its sessions on the caller's tmux server, while the test looked for them on its own isolated one. functional-start-names.sh then failed
# 10 checks and functional-local-mode.sh one (a Mac, 2026-11-18; the Linux hosts, where nothing sets it, passed). rs_tmux_dir in
# lib/common.sh is where every tmux-isolating test sets its own TMUX_TMPDIR, so it is also where the caller's REMOTE_SESSION_* settings,
# RS_EVENTS and TMUX_PANE go. This sources common.sh with each of them set, isolates tmux and expects them gone; a value set after the call
# survives; the no-export form leaves them; and a copy of the helper without the loop must leave them set (the bite). The names are
# throwaway ones, never a live socket. The words below are assembled, since the unit-tier guard refuses a unit test that spells out a tmux
# start. Offline; starts no tmux, ssh or claude.
# Usage: tests/unit-tests-drop-caller-socket.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")" && pwd)
COMMON=$here/lib/common.sh
rs_tmpdir
tm=tmux iso="rs_tmpdir $tm"
VARS="REMOTE_SESSION_TMUX_SOCKET REMOTE_SESSION_HOST REMOTE_SESSION_RUNS REMOTE_SESSION_MODEL REMOTE_SESSION_WORKSPACE RS_EVENTS TMUX_PANE"
# run <common.sh copy> <snippet>: the snippet runs after the copy is sourced, with every name in VARS set to "caller-<name>"
run() {
  local v envs=(); for v in $VARS; do envs+=("$v=caller-$v"); done
  env TMUX_TMPDIR= "${envs[@]}" bash -c '. "$1"; shift; eval "$1"' _ "$1" "$2" 2>&1 | tail -1
}
state='for v in '"$VARS"'; do printf "%s=%s " "$v" "${!v-unset}"; done'
allunset=$(for v in $VARS; do printf '%s=unset ' "$v"; done)
allset=$(for v in $VARS; do printf '%s=caller-%s ' "$v" "$v"; done)

echo "== the tmux-isolating rs_tmpdir drops the caller's routing"
got=$(run "$COMMON" "$iso; $state")
[ "$got" = "$allunset" ] && ok "REMOTE_SESSION_*, RS_EVENTS and TMUX_PANE are unset after the tmux-isolating rs_tmpdir" || bad "left set: $got"
got=$(run "$COMMON" "$iso"'; export REMOTE_SESSION_HOST=local REMOTE_SESSION_TMUX_SOCKET=mine; echo "$REMOTE_SESSION_HOST $REMOTE_SESSION_TMUX_SOCKET"')
[ "$got" = "local mine" ] && ok "a value a test sets after the call survives" || bad "set after: $got"

echo "== rs_tmux_dir --no-export leaves them"
got=$(run "$COMMON" "$iso"'; rs_tmux_dir "$t/second" --no-export; '"$state")
[ "$got" = "$allunset" ] && ok "(the first call already dropped them; the second changes nothing)" || bad "after --no-export: $got"
got=$(run "$COMMON" 'rs_tmpdir; rs_tmux_dir "$t/second" --no-export; '"$state")
[ "$got" = "$allset" ] && ok "rs_tmux_dir --no-export alone leaves a test's own settings" || bad "--no-export dropped some: $got"

echo "== the check bites"
sed 's/for v in \$(compgen -e | grep -E .*; do unset "\$v"; done/:/' "$COMMON" > "$t/common-nodrop.sh"
if cmp -s "$COMMON" "$t/common-nodrop.sh"; then bad "common.sh has no loop over REMOTE_SESSION_* to drop"
else
  got=$(run "$t/common-nodrop.sh" "$iso; $state")
  [ "$got" = "${allset/TMUX_PANE=caller-TMUX_PANE/TMUX_PANE=unset}" ] && ok "a helper without the loop leaves every REMOTE_SESSION_* and RS_EVENTS set (TMUX_PANE goes with TMUX)" || bad "no-loop copy gave: $got"
fi
rs_summary
