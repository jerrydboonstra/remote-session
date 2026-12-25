#!/usr/bin/env bash
# unit-idle-question.sh: `idle` says `question` (exit 9) when Claude asked something with AskUserQuestion and waits for the
# answer: the status file is whole and says busy, names AskUserQuestion as the open tool, its dialog is on the screen, and the
# journal's last line is PreToolUse or Permission. state() keeps today's word in every case, and every other case keeps today's
# idle word. Reads functions only (lib/status-state.sh: idle_check on a fake pane, journal and status file).
# Usage: tests/unit-idle-question.sh
# shellcheck disable=SC2154 # t is set by rs_tmpdir
set -uo pipefail
# shellcheck source=/dev/null
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=/dev/null
. "$ROOT/tests/lib/status-state.sh"
rs_tmpdir
rs_screens
# the same dialog with "Yes" as its first option: at_prompt reads that as a permission prompt
sed 's/1\. Red/1. Yes/' "$t/askuserquestion.screen" > "$t/askyes.screen"

now=$(date +%s)
# journal <age:Event,...>: lines "<time> <Event>", the ages in seconds before now
journal() {
  local p; : > "$t/x.events"
  for p in ${1//,/ }; do echo "$((now - ${p%%:*})) ${p#*:}" >> "$t/x.events"; done
}
# idle_word / state_word: what idle and state() say for the fixtures now in $t
idle_word() { RS_IDLE=1 rs_state "$t/$1.screen"; }
state_word() { local w; w=$(rs_state "$t/$1.screen"); echo "${w%% *}"; }
# check <label> <state() word> <screen> <journal> <status args...>: idle says question; state() says its own word, as today
check() {
  local label=$1 sw=$2 scr=$3 jr=$4 got s; shift 4
  journal "$jr"; rs_status "$t/x.status" "$1" written="$now" "${@:2}"
  got=$(idle_word "$scr"); s=$(state_word "$scr")
  if [ "$got" = question ]; then ok "$label: idle says question"; else bad "$label: idle says '$got', want 'question'"; fi
  if [ "$s" = "$sw" ]; then ok "$label: state() says $sw, as today"; else bad "$label: state() says '$s', want '$sw'"; fi
}
# guard <label> <word> <screen> <journal> <status args...>: idle and state() both say the word they say today
guard() {
  local label=$1 want=$2 scr=$3 jr=$4 got s; shift 4
  journal "$jr"
  if [ "$1" = nofile ]; then rm -f "$t/x.status"; else rs_status "$t/x.status" "$1" written="$now" "${@:2}"; fi
  got=$(idle_word "$scr"); s=$(state_word "$scr")
  if [ "$got" = "$want" ] && [ "$s" = "$want" ]; then ok "$label: idle and state() say '$want', as today"; else bad "$label: idle says '$got', state() says '$s', want '$want'"; fi
}
Q=(busy tool=AskUserQuestion open_tools=1)
J="30:SessionStart,20:UserPromptSubmit"

echo "== a question waits: the file, the open tool and the dialog agree"
check "PreToolUse last" busy askuserquestion "$J,19:PreToolUse" "${Q[@]}"
check "Permission in the file's own second" busy askuserquestion "$J,19:PreToolUse,0:Permission" "${Q[@]}"
check "PreToolUse a second newer than the file" busy askuserquestion "$J,4:PreToolUse" "${Q[@]}" written="$((now - 5))"
check "first option is Yes, Permission last" permission askyes "$J,19:PreToolUse,0:Permission" "${Q[@]}"

echo "== the same file with a reason not to say question: today's word"
guard "the dialog is gone" busy "done" "$J,19:PreToolUse" "${Q[@]}"
guard "another tool is open" busy askuserquestion "$J,19:PreToolUse" busy tool=Bash open_tools=1
guard "no tool is open" busy askuserquestion "$J,19:PreToolUse" busy tool=AskUserQuestion open_tools=0
guard "a subagent's real permission prompt while a question is open" permission permission "$J,19:PreToolUse,0:Permission" permission permission_source=screen tool=AskUserQuestion open_tools=2
guard "the question was just answered (PostToolUse last)" busy askuserquestion "$J,19:PreToolUse,0:PostToolUse" "${Q[@]}"
guard "a file from before a /clear" busy askuserquestion "30:SessionStart,20:UserPromptSubmit,19:PreToolUse,12:SessionEnd,11:SessionStart,10:UserPromptSubmit,9:PreToolUse" "${Q[@]}" written="$((now - 15))"
guard "an unfinished snapshot" busy askuserquestion "$J,19:PreToolUse" "${Q[@]}" end=6
guard "a pid that isn't this pane's claude" busy askuserquestion "$J,19:PreToolUse" "${Q[@]}" pid=555
guard "a prompt the file did not count" busy askuserquestion "$J,19:PreToolUse" "${Q[@]}" prompts=2
guard "no status file" busy askuserquestion "$J,19:PreToolUse" nofile
RS_SOURCE=screen guard "the source is the screen" busy askuserquestion "$J,19:PreToolUse" "${Q[@]}"

echo "== --why: the note carries nothing new"
journal "$J,19:PreToolUse"; rs_status "$t/x.status" "${Q[@]}" written="$now"
w=$(rs_state "$t/askuserquestion.screen")
if [[ $w == "busy status status file age "[0-9]*s ]]; then ok "state_why: $w"; else bad "state_why changed: '$w'"; fi
rs_summary
