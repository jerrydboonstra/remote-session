#!/usr/bin/env bash
# run-tests.sh: the offline tests, one line each. Usage: bash run-tests.sh [--shard K/N] [folder]
# Targets bash 3.2 too, for contributors on Macs. Every shard runs all unit tests, then every Nth non-unit test by name,
# starting with the Kth (1-based). live.sh and cloud-live.sh are excluded before counting. K and N are positive integers
# of at most nine digits, with K <= N; invalid shard arguments exit 64 before any test runs.
# Runs every *.sh directly in the folder (default: tests/ beside this script; subfolders are not read), the unit-* scripts
# first, except live.sh and cloud-live.sh, which drive real Claude Code and spend your plan. A test that exits 0 prints "ok",
# one that exits 2 prints "SKIP", and any other exit prints "FAIL", the test's own FAIL lines, each with the line after it (up to 20 lines) and the last 20 lines of its output. Exits 1 when any
# test failed, else 0. REMOTE_SESSION_HOST is "local" unless you set it. Each test runs with XDG_CONFIG_HOME cleared. Needs bash, tmux, git and python3.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
shard= sk=1 sn=1
if [ "${1:-}" = --shard ]; then
  shard=${2:-}
  if [[ ! $shard =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]]; then
    echo "run-tests.sh: expected --shard K/N with 1 <= K <= N" >&2; exit 64
  fi
  sk=${BASH_REMATCH[1]} sn=${BASH_REMATCH[2]}
  # Bound the values before shell arithmetic, so an oversized argument cannot wrap around.
  if [ "${#sk}" -gt 9 ] || [ "${#sn}" -gt 9 ] || [ "$sk" -gt "$sn" ]; then
    echo "run-tests.sh: expected --shard K/N with 1 <= K <= N (at most nine digits each)" >&2; exit 64
  fi
  shift 2
  [ "$#" -le 1 ] || { echo "run-tests.sh: expected --shard K/N [folder]" >&2; exit 64; }
fi
dir=${1:-$here/tests}
[ -d "$dir" ] || { echo "run-tests.sh: no folder $dir" >&2; exit 64; }
export REMOTE_SESSION_HOST=${REMOTE_SESSION_HOST:-local}
out=$(mktemp -d) || exit 1
trap 'rm -rf "$out"' EXIT
fail=0
run_one() {
  local t=$1 name rc=0
  [ -f "$t" ] || return 0
  name=${t##*/}
  case "$name" in live.sh|cloud-live.sh) return 0 ;; esac
  # a test that fakes HOME must not read the runner's config folder, so XDG_CONFIG_HOME is cleared for each one
  env -u XDG_CONFIG_HOME bash "$t" > "$out/out.txt" 2>&1 || rc=$?
  if [ "$rc" = 0 ]; then echo "ok    $name"
  elif [ "$rc" = 2 ]; then echo "SKIP  $name"
  else echo "FAIL  $name"; awk 'p { print; p = /^ *FAIL /; next } /^ *FAIL / { print; p = 1 }' "$out/out.txt" | head -n 20; tail -n 20 "$out/out.txt"; fail=1; fi
}
# Sort only the shard's file list in a subshell: tests keep the caller's locale.
test_files() (
  [ -z "$shard" ] || export LC_ALL=C
  printf '%s\0' "$dir"/*.sh
)
for t in "$dir"/unit-*.sh; do run_one "$t"; done
i=0
while IFS= read -r -d '' t; do
  case ${t##*/} in unit-*|live.sh|cloud-live.sh) continue ;; esac
  [ -f "$t" ] || continue
  i=$((i + 1))
  if [ -n "$shard" ] && [ $(((i - 1) % sn + 1)) -ne "$sk" ]; then continue; fi
  run_one "$t"
done < <(test_files)
exit $fail
