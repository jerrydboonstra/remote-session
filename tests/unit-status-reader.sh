#!/usr/bin/env bash
# unit-status-reader.sh: when state() takes the status file a session's mod writes (<name>.status, beside <name>.events), and
# when it falls back to today's events-and-screen read. The file is taken only when it is whole (end= matches seq=), its pid is
# the claude under the pane, and nothing in the events journal is newer than it: no SessionEnd at or after its written= second,
# the same number of prompts (UserPromptSubmit lines since the last SessionStart or SessionEnd), no line in a later second, and,
# for a line in the same second, a state that agrees with that line (an idle, aborted file also wins: an interrupt fires no hook).
# Reads functions only: tmux, ps, the screen and sleep are faked (lib/status-state.sh). Usage: tests/unit-status-reader.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib/status-state.sh"
rs_tmpdir
rs_screens
now=$(date +%s)
# journal <epoch> <event> [<epoch> <event>]...: the events file, one line a pair; no pairs: no journal file
journal() { rm -f "$t/x.events"; while [ $# -gt 1 ]; do echo "$1 $2" >> "$t/x.events"; shift 2; done; }
st() { rs_status "$t/x.status" "$@"; }
# expect <what> <screen> <word> [source]: the word, and with a source, where it came from
expect() {
  local got w s
  got=$(rs_state "$t/$2.screen"); read -r w s _ <<<"$got"
  if [ "$w" = "$3" ] && { [ -z "${4:-}" ] || [ "$s" = "$4" ]; }; then ok "$1: $w${4:+ from $4}"; else bad "$1: got '$got', want '$3${4:+ $4}'"; fi
}
interrupted() { grep -c ' Interrupted$' "$t/x.events" 2>/dev/null || true; }

echo "== an aborted turn is idle at once: no read of the turn-ended line, no Interrupted line"
journal $((now - 30)) SessionStart $((now - 20)) UserPromptSubmit
st idle aborted=true written=$now
expect "aborted=true, the last event an old prompt" done idle status
[ "$(rs_turn_reads)" = 0 ] && ok "the turn-ended line was not read" || bad "the turn-ended line was read $(rs_turn_reads) times"
[ "$(interrupted)" = 0 ] && ok "no Interrupted line was written" || bad "$(interrupted) Interrupted lines: $(cat "$t/x.events")"
[ ! -s "$t/sleeps" ] && ok "nothing was waited for" || bad "slept: $(tr '\n' ' ' < "$t/sleeps")"
journal $((now - 30)) SessionStart $((now - 20)) UserPromptSubmit
rm -f "$t/x.status"
expect "control: the same pane and journal with no status file" done idle "$([ -z "${RS_NO_SOURCE:-}" ] && echo events)"
[ "$(rs_turn_reads)" = 2 ] && ok "today reads the turn-ended line twice" || bad "control read it $(rs_turn_reads) times"

echo "== guard: a file that is not usable changes nothing (the words are today's for the same screen and events)"
# same <what> <screen> <events...>: today's word, with no file, then the same call with the broken file in $t/broken
same() {
  local what=$1 scr=$2 want got; shift 2
  journal "$@"; rm -f "$t/x.status"; want=$(rs_state "$t/$scr.screen"); want=${want%% *}
  journal "$@"; cp "$t/broken" "$t/x.status"; got=$(rs_state "$t/$scr.screen"); got=${got%% *}
  [ "$got" = "$want" ] && ok "$what, $scr screen, last event ${*: -1}: $got" || bad "$what, $scr screen, last event ${*: -1}: '$got' with the file, '$want' without"
}
broken() {
  local what=$1; shift
  rs_status "$t/broken" "$@"
  "${mangle:-true}" "$t/broken"
  same "$what" done $((now - 30)) SessionStart $((now - 20)) Stop
  same "$what" busy $((now - 3)) UserPromptSubmit
  same "$what" permission $((now - 3)) Permission
  same "$what" help $((now - 3)) Stop
}
broken "end= not equal to seq=" permission end=6
truncate_tail() { local n; n=$(wc -c < "$1"); head -c $((n - 7)) "$1" > "$1.cut"; mv "$1.cut" "$1"; }
mangle=truncate_tail broken "a truncated file" permission
broken "a pid that is not the claude under the pane" permission pid=999
broken "an empty pid" permission pid=

echo "== a valid file wins over the screen, and REMOTE_SESSION_STATE_SOURCE=screen takes it out of the read"
journal $((now - 30)) SessionStart $((now - 20)) UserPromptSubmit
st busy written=$now
expect "auto: the file says busy, the screen a finished turn" done busy status
RS_SOURCE=screen expect "screen: the same file is not read" done idle events

echo "== freshness (each against a journal that moved on without the file)"
T=$((now - 10))
journal $((T - 5)) SessionStart $((T + 1)) UserPromptSubmit
st idle written=$T prompts=1
expect "(1) an idle file at T and a prompt at T+1" busy busy events
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T UserPromptSubmit
st idle aborted=true written=$T prompts=1
expect "(2) a second prompt at T that the file never counted (its busy write failed)" busy busy events
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T UserPromptSubmit $T PreToolUse
st idle aborted=true written=$T prompts=2
expect "(3) an abort after the second prompt, in the same second as its tool" done idle status
[ "$(interrupted)" = 0 ] && ok "(3) no Interrupted line" || bad "(3) wrote an Interrupted line"
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T Permission
st busy written=$T
expect "(4) a busy file and a Permission line in the same second" permission permission events
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T PreToolUse
st busy written=$T
expect "(5) a busy file and a PreToolUse in the same second" done busy status
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T UserPromptSubmit
st idle aborted=true written=$T prompts=1
expect "(6) one prompt, an unprompted turn, an abort, then a prompt whose busy write failed" busy busy events
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T UserPromptSubmit
st busy written=$T prompts=2
expect "(7) the second prompt's own write succeeded" done busy status
journal $((T - 5)) SessionStart $((T - 3)) UserPromptSubmit
st idle aborted=true written=$T prompts=1
expect "an interrupt a few seconds after the last line (the usual Esc)" done idle status
journal $((T - 5)) SessionStart $((T - 1)) UserPromptSubmit $T Stop
st busy written=$T
expect "a busy file and a Stop in the same second" done idle events
journal $((T - 20)) SessionStart $((T - 15)) UserPromptSubmit $((T - 12)) SessionStart $((T - 5)) UserPromptSubmit
st busy written=$T prompts=1
expect "prompts are counted from the last SessionStart (a compaction logs one)" done busy status

echo "== /clear: the file must be written after the last SessionEnd"
journal $((T - 20)) SessionStart $T SessionEnd $T SessionStart
st busy written=$((T - 5)) prompts=0
expect "a file from before the SessionEnd" done idle events
st busy written=$T prompts=0
expect "the same second as the SessionEnd: not trusted" done idle events
st busy written=$((T + 1)) prompts=0
expect "rewritten a second later: taken" done busy status

echo "== the file's other words"
journal $((T - 5)) SessionStart $((T - 3)) UserPromptSubmit
st idle written=$T
expect "idle with a dialog on the screen" help dialog status
st permission permission_source=screen written=$T tool=Bash
expect "permission_source=screen, and the pane is at the prompt" permission permission status
expect "permission_source=screen, the prompt gone and the turn over: today's read" done idle events
# the case above made today's path write an Interrupted line: a fresh journal
journal $((T - 5)) SessionStart $((T - 3)) UserPromptSubmit
st permission permission_source=status written=$T
expect "permission_source=status" busy permission status
# the case above made today's path write an Interrupted line: a fresh journal
journal $((T - 5)) SessionStart $((T - 3)) UserPromptSubmit
st ended written=$T reason=other
expect "ended with claude still up: today's read" busy busy events
st busy written=$T
expect "a usage limit on the screen comes first" limit limit
RS_PANE=missing expect "no tmux session" busy missing
RS_PANE=exited expect "no claude under the pane" busy exited
st bogus written=$T
expect "an unknown state word falls back" done idle events

rs_summary
