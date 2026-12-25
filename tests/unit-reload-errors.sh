#!/usr/bin/env bash
# Batch reload keeps stderr separate on success, including unconfirmed results; bash 3.2 compatible. No provider calls.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/lib/host-2-screen.sh"
rs_tmpdir
STATE=$t/state; mkdir -p "$STATE"; touch "$STATE/first.events" "$STATE/second.events"
for result in reloaded unconfirmed failed; do
  out=$( (
    set -- --all '' ''
    cmd=reload SOCK='' S='' RL=''
    codex_gate() { :; }
    claude_name() { return 0; }
    plain_ours() { return 1; }
    tm() { printf 'rs-first\t%%1\tclaude\t0.0\t\nrs-second\t%%2\tclaude\t0.0\t\n'; }
    reload_pane() {
      printf 'warning without newline' >&2
      if [ "$result" = failed ] && [ "$S" = rs-first ]; then printf '\nlock failure\n' >&2; exit 5; fi
      case $result in (unconfirmed) RL='unconfirmed (read the screen)' ;; (*) RL=reloaded ;; esac
    }
    . "$root/lib/host-3-commands.sh"
  ) 2>"$t/stderr"); rc=$?
  case $result in
    reloaded)
      [ "$rc" = 0 ] && [ "$out" = $'first: reloaded\nsecond: reloaded' ] && ok 'successful batch lines contain only reload status' || bad "successful batch: exit $rc: $out"
      grep -q 'warning without newline' "$t/stderr" && ok 'successful warnings remain on stderr' || bad 'successful warning was swallowed or moved' ;;
    unconfirmed)
      [ "$rc" = 5 ] && [ "$out" = $'first: unconfirmed (read the screen)\nsecond: unconfirmed (read the screen)' ] && ok 'success stderr cannot hide an unconfirmed result' || bad "unconfirmed batch: exit $rc: $out" ;;
    failed)
      [ "$rc" = 5 ] && [[ $out == *'lock failure'* && $out == *'second: reloaded'* ]] && ok 'failure reason is reported and the next session is processed' || bad "failed batch: exit $rc: $out" ;;
  esac
done
rs_summary
