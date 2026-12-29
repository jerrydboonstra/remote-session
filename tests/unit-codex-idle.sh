#!/usr/bin/env bash
# Codex idle dispatch with saved screens and pure function seams; no terminal or provider starts.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/lib/host-2-codex.sh"
rs_tmpdir
STATE=$t/state; mkdir "$STATE"
printf 'keep\n' > "$STATE/demo.status"
NAME_RE='^[a-z][a-z0-9-]*$'
cmd=idle
codex_lookup() { printf '%s\n' socket default rs-demo '100/$1/200'; }
codex_alive() { return "$mock_alive"; }
fail() { echo "remote-session: $*" >&2; exit 5; }
pane() {
  local index=0
  [ ! -f "$t/index" ] || read -r index < "$t/index"
  printf '%s\n' "$((index + 1))" > "$t/index"
  [ "${pane_fail:-}" != "$index" ] || return 1
  if [ "$index" = 0 ]; then cat "$first"; else cat "$second"; fi
}
sleep() { printf '%s\n' "$*" >> "$t/sleeps"; }
check() {
  local label=$1 expected=$2 code=$3 why=${4:-} got rc=0 before after
  rm -f "$t/index" "$t/sleeps"
  before=$(ls -lA "$STATE"; cat "$STATE/demo.status")
  got=$(codex_gate demo "$why" 2>&1) || rc=$?
  after=$(ls -lA "$STATE"; cat "$STATE/demo.status")
  [ "$got" = "$expected" ] && [ "$rc" = "$code" ] && ok "$label: $code" || bad "$label: wanted $code/$expected, got $rc/$got"
  [ "$before" = "$after" ] && ok "$label leaves state files alone" || bad "$label wrote state"
}
mock_alive=0
for file in "$root/tests/fixtures-codex/0.174.0/"*.screen "$root/tests/fixtures-codex/update-0.160.0.screen"; do
  first=$file; second=$file
  case ${file##*/} in
    unsent-30-lines-200.screen) word=busy; rc=1 ;;
    ready-*|done-*) word=idle; rc=0 ;; busy-*) word=busy; rc=1 ;; approval-*) word=permission; rc=2 ;;
    unsent-*) word=typed; rc=6 ;; *) word=dialog; rc=9 ;;
  esac
  check "${file##*/}" "$word" "$rc"
done
for file in "$root/tests/fixtures-codex/0.179.0/"*queued*.screen; do
  first=$file; second=$file
  check "${file##*/}" busy 1
done
first=$root/tests/fixtures-codex/0.174.0/ready-200.screen
second=$root/tests/fixtures-codex/0.174.0/busy-200.screen
check 'ready then busy' busy 1
[ "$(cat "$t/sleeps" 2>/dev/null)" = 0.5 ] && [ "$(cat "$t/index" 2>/dev/null)" = 2 ] && ok 'two readings exactly 0.5 seconds apart' || bad 'ready was not checked again after 0.5 seconds'
printf 'unrecognized screen\n' > "$t/unknown"
first=$t/unknown; second=$first
check unknown $'dialog\nsource: screen, unknown' 9 why
mock_alive=1
check 'Codex quit' $'exited\nsource: screen, exited' 3 why
mock_alive=2
rm -f "$t/index"
out=$(codex_gate demo why 2>&1); rc=$?
[ "$rc" = 5 ] && [[ $out == remote-session:* ]] && [[ $out != *$'\n'* ]] && [ ! -f "$t/index" ] && ok 'unknown process check: one diagnostic, no state word or screen read' || bad "unknown process: $rc/$out"
mock_alive=0
first=$root/tests/fixtures-codex/0.174.0/ready-200.screen; second=$first
for pane_fail in 0 1; do
  rm -f "$t/index"
  out=$(codex_gate demo why 2>&1); rc=$?
  [ "$rc" = 5 ] && [[ $out == remote-session:*screen* ]] && [[ $out != *$'\n'* ]] && ok "pane read $pane_fail failure has no state word" || bad "pane read $pane_fail: $rc/$out"
done
rs_summary
