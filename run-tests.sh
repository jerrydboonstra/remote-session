#!/usr/bin/env bash
# run-tests.sh: the offline tests, one line each. Usage: bash run-tests.sh [folder]
# Runs every *.sh directly in the folder (default: tests/ beside this script; subfolders are not read), the unit-* scripts
# first, except live.sh and cloud-live.sh, which drive real Claude Code and spend your plan. A test that exits 0 prints "ok",
# one that exits 2 prints "SKIP", and any other exit prints "FAIL", the test's own FAIL lines, each with the line after it (up to 20 lines) and the last 20 lines of its output. Exits 1 when any
# test failed, else 0. Each unit-* test runs under tools/unit-guard (two folders up), as `make test` runs it, so a unit test that
# starts or fakes tmux, ssh or claude fails here as it does there; without that folder (a copy of this plugin on its own) they run
# on plain bash and one line says so. REMOTE_SESSION_HOST is "local" unless you set it. Each test runs with XDG_CONFIG_HOME cleared. Needs bash, tmux, git and python3.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
dir=${1:-$here/tests}
[ -d "$dir" ] || { echo "run-tests.sh: no folder $dir" >&2; exit 64; }
export REMOTE_SESSION_HOST=${REMOTE_SESSION_HOST:-local}
out=$(mktemp -d) || exit 1
trap 'rm -rf "$out"' EXIT
fail=0
guard=$here/../../tools/unit-guard
[ -f "$guard" ] || { guard=""; echo "unit-guard not found: unit tier unguarded"; }
run_one() {
  local t=$1 name rc=0 cmd
  [ -f "$t" ] || return 0
  name=${t##*/}
  case "$name" in live.sh|cloud-live.sh) return 0 ;; esac
  cmd=("$t"); case $name in unit-*) [ -z "$guard" ] || cmd=("$guard" "$t") ;; esac
  # a test that fakes HOME must not read the runner's config folder, so XDG_CONFIG_HOME is cleared for each one
  env -u XDG_CONFIG_HOME bash "${cmd[@]}" > "$out/out.txt" 2>&1 || rc=$?
  if [ "$rc" = 0 ]; then echo "ok    $name"
  elif [ "$rc" = 2 ]; then echo "SKIP  $name"
  else echo "FAIL  $name"; awk 'p { print; p = /^ *FAIL /; next } /^ *FAIL / { print; p = 1 }' "$out/out.txt" | head -n 20; tail -n 20 "$out/out.txt"; fail=1; fi
}
for t in "$dir"/unit-*.sh; do run_one "$t"; done
for t in "$dir"/*.sh; do
  case ${t##*/} in unit-*) continue ;; esac
  run_one "$t"
done
exit $fail
