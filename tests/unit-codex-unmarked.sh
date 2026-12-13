#!/usr/bin/env bash
# Dispatch must stop before Claude's waits and typing for an unmarked Codex process.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
for command in idle send; do
  trace=$t/$command.trace
  out=$(
    exec 2>&1
    . "$root/lib/host-2-codex.sh"
    cmd=$command NAME_RE='^[a-z][a-z0-9-]*$' S=rs-demo SOCK='' dflt=''
    fail() { echo "remote-session: $*" >&2; exit 5; }
    sess() { S=rs-demo; }
    codex_lookup() { return 1; }
    codex_query() { echo 'rs-demo||700|$3|1700'; }
    codex_snapshot() { printf '10\tstamp\t/bin/bash\n11\tstamp\t/runtime/codex\n'; }
    codex_alive() { return 0; }
    claude_name() { [ "$1" = claude ]; }
    sleep() { echo sleep >> "$trace"; }
    put() { echo paste >> "$trace"; }
    # hold: sleep is a trace-only stub above; any call proves the refusal came too late.
    state_why() { echo Claude >> "$trace"; sleep 0.2; put; exit 97; }
    codex_gate demo hello
    state_why
  ); rc=$?
  [ "$rc" = 5 ] && ok "$command stops at the unmarked refusal" || bad "$command reached Claude: exit $rc: $out"
  [ "$out" = 'remote-session: demo runs Codex but was not started by remote-session start --cli codex; restart it that way to use idle or send with it' ] \
    && ok "$command gives the named restart" || bad "$command diagnostic: $out"
  [ ! -s "$trace" ] && ok "$command reaches no Claude state, sleep or paste" || bad "$command trace: $(cat "$trace")"
done
rs_summary
