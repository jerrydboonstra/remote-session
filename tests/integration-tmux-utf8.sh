#!/usr/bin/env bash
# integration-tmux-utf8.sh: remote-session works when its caller has no UTF-8 locale. Without one, tmux writes the tab in
# `list-panes -F` output as an underscore, and the script splits that output on tabs (here_first, reload --all), so a session
# on this machine reads as missing and a hand-made pane reads as not Claude Code. This runs integration-host-fallback.sh and
# integration-reload.sh, which cover both, under `env -i` with nothing but PATH and HOME (no locale at all), and again with
# LC_ALL=C, which a bare-environment caller can set. It edits neither module. The four runs go side by
# side, each in its own temp folder and tmux server. A failing module's output is kept in a new temp folder, named on its line. Exit 2 (a skip) without tmux: nothing below could run.
# Runs offline. Usage: tests/integration-tmux-utf8.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, which the two modules run claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
rs_tmpdir
tmuxdir=$(dirname "$(command -v tmux)")
# run <case> <module> [VAR=value]: the module under a bare environment; its output and exit status go in $t
run() { local c=$1 m=$2; shift 2
  ( env -i PATH="$tmuxdir:/usr/bin:/bin" HOME="$HOME" "$@" bash "$here/$m.sh" > "$t/$c.$m.out" 2>&1; echo $? > "$t/$c.$m.rc" ) & }
for m in integration-host-fallback integration-reload; do
  run nolocale "$m"
  run lcallc "$m" LC_ALL=C
done
wait
for c in nolocale lcallc; do
  case $c in nolocale) what="no locale variable at all" ;; lcallc) what="LC_ALL=C" ;; esac
  echo "== $what"
  for m in integration-host-fallback integration-reload; do
    rc=$(cat "$t/$c.$m.rc" 2>/dev/null || echo missing)
    # a skip (2) means the module found no tmux, which the check above ruled out: that is a failure here
    if [ "$rc" = 0 ]; then ok "$m passes: $(grep -E 'passed,' "$t/$c.$m.out" | tail -1)"
    else   # the output is kept: $t goes when this script exits, and a failure that shows only under load can't be rerun for its text
      kept=${kept:-$(mktemp -d "${TMPDIR:-/tmp}/rs-tmux-utf8-failed.XXXXXX")}; cp "$t/$c.$m.out" "$kept/"
      bad "$m exit $rc: $(grep -E 'passed,' "$t/$c.$m.out" | tail -1); output kept in $kept/$c.$m.out; first failures: $(grep -m2 'FAIL' "$t/$c.$m.out" | cut -c1-400 | paste -sd'|' -)"; fi
  done
done
rs_summary
