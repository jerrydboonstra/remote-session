#!/usr/bin/env bash
# Session-only cleanup reports a HUP survivor and leaves it alive. The fake exits itself within 60s.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
echo hup > "$t/how"
rs start failed demo --cli codex --mode auto
pid=$(cat "$t/log/failed/pid")
[ "$rc" = 5 ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] && ! tmux has-session -t '=rs-failed' 2>/dev/null \
  && ok 'failed start ends its session and prints the final none line' || bad "failed start: $rc: $out"
grep -q "still running after failed ended:.*$pid (" <<<"$out" && kill -0 "$pid" 2>/dev/null \
  && ok 'failed start reports the HUP survivor without ending it' || bad "survivor: $out"
echo hup-ready > "$t/how"
started stopped
pid=$(cat "$t/log/stopped/pid")
rs stop stopped
[ "$rc" = 0 ] && grep -qF 'stopped stopped (codex session ended)' <<<"$out" && grep -q "still running after stopped ended:.*$pid (" <<<"$out" \
  && kill -0 "$pid" 2>/dev/null && ok 'stop exits 0, lists its survivor and leaves it alive' || bad "stop survivor: $rc: $out"
rs stop stopped
[ "$rc" = 0 ] && grep -q 'was not running' <<<"$out" && kill -0 "$pid" 2>/dev/null \
  && ok 'second stop uses normal missing-session behavior and does not end the survivor' || bad "second stop: $rc: $out"
touch "$t/release"
for n in failed stopped; do
  pid=$(cat "$t/log/$n/pid")
  for _ in $(seq 1 50); do
    st=$(ps -p "$pid" -o stat= 2>/dev/null) || break
    [[ $st != *Z* ]] || break
    sleep 0.1 # poll: only the known fake pid, bounded at five seconds.
  done
done
rs_summary
