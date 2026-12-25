#!/usr/bin/env bash
# unit-state-parity.sh: the two sources of a state word stay in step. One table, a row per state word: a status-file fixture
# and a screen-and-events fixture of the same moment. Each row must give the row's word from both: with the status file (and
# REMOTE_SESSION_STATE_SOURCE=auto) and from the screen and events alone. A word the status file can decide must come from it
# (so a row can't pass on the fallback twice), every word must be one code() maps, and code() must have no word without a row
# but typed and question (idle's own reads add those two after state(): a draft in the box, a waiting AskUserQuestion; the
# second has its cases in unit-idle-question.sh). A later word (a stuck turn) adds a row of its own,
# with the word the screen side gives for it today. Reads functions only (lib/status-state.sh). Usage: tests/unit-state-parity.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib/status-state.sh"
rs_tmpdir
rs_screens

# word | who must answer with the file | pane | status file: state and keys | its screen | its journal | fallback: screen | journal
# A journal is "age:Event" pairs, age in seconds before now.
rows='idle|status||idle|done|30:SessionStart,20:UserPromptSubmit|done|30:SessionStart,20:UserPromptSubmit,10:Stop
idle|status||idle aborted=true|done|30:SessionStart,20:UserPromptSubmit|done|30:SessionStart,20:UserPromptSubmit
busy|status||busy|busy|30:SessionStart,20:UserPromptSubmit|busy|30:SessionStart,2:UserPromptSubmit
busy|status||busy tool=AskUserQuestion open_tools=1|askuserquestion|30:SessionStart,20:UserPromptSubmit,19:PreToolUse|askuserquestion|30:SessionStart,20:UserPromptSubmit,19:PreToolUse
busy|status||busy progress=1|busy|3000:SessionStart,2000:UserPromptSubmit|busy|3000:SessionStart,2000:UserPromptSubmit
permission|status||permission permission_source=screen tool=Bash|permission|30:SessionStart,20:UserPromptSubmit,19:PreToolUse|permission|30:SessionStart,20:UserPromptSubmit,19:PreToolUse,13:Permission
dialog|status||idle|help|30:SessionStart,20:UserPromptSubmit|help|30:SessionStart,20:UserPromptSubmit,10:Stop
limit|||busy|limit|30:SessionStart,20:UserPromptSubmit|limit|30:SessionStart,20:UserPromptSubmit
missing||missing|busy|busy|30:SessionStart,20:UserPromptSubmit|busy|30:SessionStart,20:UserPromptSubmit
exited||exited|ended|busy|30:SessionStart,20:UserPromptSubmit|busy|30:SessionStart,20:UserPromptSubmit'

journal() {
  local p now; now=$(date +%s); : > "$t/x.events"
  for p in ${1//,/ }; do echo "$((now - ${p%%:*})) ${p#*:}" >> "$t/x.events"; done
}
# row_check <row>: prints nothing when both sources give the row's word (and the file answered where it must), else what differs
row_check() {
  local word src pane spec sscr sj fscr fj a asrc b
  IFS='|' read -r word src pane spec sscr sj fscr fj <<<"$1"
  journal "$sj"; rs_status "$t/x.status" $spec
  read -r a asrc _ <<<"$(RS_PANE=$pane rs_state "$t/$sscr.screen")"
  journal "$fj"; rm -f "$t/x.status"
  read -r b _ <<<"$(RS_PANE=$pane rs_state "$t/$fscr.screen")"
  [ "$a" = "$word" ] || echo "the status file gives '$a', want '$word'"
  [ "$b" = "$word" ] || echo "the screen and events give '$b', want '$word'"
  [ -z "$src" ] || [ "$asrc" = "$src" ] || echo "the word came from '$asrc', want '$src'"
}

echo "== the comparison finds a planted mismatch"
planted='busy|status||idle|done|30:SessionStart,20:UserPromptSubmit|busy|30:SessionStart,2:UserPromptSubmit'
out=$(row_check "$planted")
grep -q "the status file gives 'idle', want 'busy'" <<<"$out" && ok "a status fixture that says another word is named" || bad "the planted row was not named: ${out:-nothing}"

echo "== the table"
n=0
while IFS= read -r row; do
  n=$((n + 1)); out=$(row_check "$row"); w=${row%%|*}; spec=$(cut -d'|' -f4 <<<"$row")
  [ -z "$out" ] && ok "row $n, $w ($spec): both sources agree" || bad "row $n, $w ($spec): $(tr '\n' ';' <<<"$out")"
done <<<"$rows"

echo "== every word has a row, and every row's word is one code() maps"
codes=$( (set -- "" idle; . "$ROOT"/lib/host-2-screen.sh; declare -f code) | grep -oE '^ +[a-z]+\)' | tr -d ' )' | sort -u)
# code() reaches missing through its default arm
want=$(printf '%s\n' $codes missing | grep -vx typed | sort -u | tr '\n' ' ')
want=${want//question /}
have=$(cut -d'|' -f1 <<<"$rows" | sort -u | tr '\n' ' ')
[ "$want" = "$have" ] && ok "rows and code() name the same words: $have" || bad "code() has '$want', the table has '$have'"

rs_summary
