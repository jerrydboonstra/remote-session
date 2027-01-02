#!/usr/bin/env bash
# A Codex start in a linked worktree warns when its common git folder is not writable (no covering --add-dir) and starts anyway.
# Offline: a scratch repo and linked worktree, Codex stubbed, no ssh, tmux or model.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
export HOME=$t/home; mkdir -p "$HOME"
canon() { python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
bounded() { shift; "$@"; }
fail() { echo "refused: $*" >&2; return 1; }
start_dir_ok() { :; }
. "$root/lib/host-2-codex.sh"
eval "$(sed -n '/^protected_dirs() {/,/^}/p;/^protected_hit() {/,/^}/p' "$root/lib/host-2-cloud.sh")"
RUNS=$t STATE=$t/state RCF=$t/config; mkdir -p "$STATE" "$RCF"
mkdir -p "$t/bin"; printf '#!/bin/sh\nexit 0\n' > "$t/bin/codex"; chmod +x "$t/bin/codex"; PATH=$t/bin:$PATH
git -c init.defaultBranch=main init -q "$t/base" && git -C "$t/base" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$t/base" worktree add -q "$t/wt" -b side
git -C "$t/base" worktree add -q "$t/wt2" -b side2
common=$(canon "$t/base/.git")
mkdir -p "$t/other"
run() { d=$1 adirs=$2; codex_check 2>"$t/err"; rc=$?; err=$(<"$t/err"); }
run "$t/wt" ""
[ "$rc" = 0 ] && [[ $err == *"common git folder $common"* && $err == *"--add-dir $common"* && $err == *"starts anyway"* ]] \
  && ok 'linked worktree with no --add-dir warns, naming the common git folder, and starts' || bad "no warn: rc=$rc err=$err"
run "$t/wt" "$common"
[ "$rc" = 0 ] && [ -z "$err" ] && ok '--add-dir of the common git folder: no warning' || bad "covered warned: rc=$rc err=$err"
run "$t/wt2" "$t/other"$'\n'"$common"
[ "$rc" = 0 ] && [ -z "$err" ] && ok 'covering --add-dir among several: no warning' || bad "several warned: $err"
run "$t/wt" "$t/other"
[[ $err == *"common git folder"* ]] && ok 'an unrelated --add-dir still warns' || bad "unrelated silenced: $err"
mkdir -p "$common-x"; run "$t/wt" "$common-x"
[[ $err == *"common git folder"* ]] && ok 'a sibling folder sharing the name prefix does not cover it' || bad "sibling silenced: $err"
run "$t/wt" "$t/base"
[ "$rc" = 0 ] && [ -z "$err" ] && ok '--add-dir of a parent of the common git folder covers it' || bad "parent warned: rc=$rc err=$err"
run "$t/base" ""
[ "$rc" = 0 ] && [ -z "$err" ] && ok 'a main checkout (git folder inside the workspace): no warning' || bad "main warned: $err"
mkdir -p "$t/plain"; run "$t/plain" ""
[ "$rc" = 0 ] && [ -z "$err" ] && ok 'a folder outside git: no warning' || bad "plain warned: $err"
rs_summary
