#!/usr/bin/env bash
# A lost Enter followed by a different visible piece of the same tall draft; no provider starts.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
echo send-moving > "$t/how"
started moving
text=$(cat "$root/tests/fixtures-codex/0.174.0/after-esc-30-lines.txt")
rs send moving "$text"
[ "$rc" = 5 ] && ok 'moved own draft is unconfirmed' || bad "moved draft: $rc/$out"
grep -qF 'not confirmed: the text is still in the box' <<<"$out" && ok 'moved own draft has the still-in-box diagnostic' || bad "moved own draft diagnostic: $out"
[ "$(cat "$t/log/moving/paste-count")" = 1 ] && ok 'pasted once' || bad 'wrong paste count'
[ "$(cat "$t/log/moving/enters")" = 1 ] && ok 'changed drawing holds back second Enter' || bad 'wrong Enter count'
[ "$(cat "$t/log/moving/messages.json")" = '[]' ] && ok 'nothing submitted' || bad 'unexpected submission'
stopped moving
# A send that began busy: the screen changes after the paste, or after the Tab. One session each case.
echo ready > "$t/how"
mkdir -p "$t/control"
number() { if [ -f "$t/log/$1/$2" ]; then cat "$t/log/$1/$2"; else echo 0; fi; }
moving_case() { # <case> <exit> <words> <enters> <tabs>
  local name=q-$1 got
  started "$name"
  python3 -I "$root/tests/lib/codex-queue-screens.py" "$t/control/next" "$1" || bad "screens: $1"
  python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d.update(kind="send-ready"); json.dump(d, open(sys.argv[1], "w"))' "$t/control/next"
  mv "$t/control/next" "$t/control/$name.json"
  for _ in $(seq 1 50); do
    cmp -s "$t/control/$name.json" "$t/log/$name/control-applied" && break
    sleep 0.1 # poll: at most five seconds for the offline peer's control acknowledgment.
  done
  rs send "$name" 'say hello'
  if [ "$rc" = "$2" ]; then ok "$1: exit $2"; else bad "$1: wanted $2, got $rc: $out"; fi
  if grep -qF -- "$3" <<<"$out"; then ok "$1: $3"; else bad "$1: missing '$3': $out"; fi
  if [ "$5" = 1 ]; then
    if ! grep -qF 'sent the message' <<<"$out"; then ok "$1: never says sent after Tab"; else bad "$1: said sent: $out"; fi
  fi
  got="$(number "$name" paste-count)/$(number "$name" enters)/$(number "$name" tabs)"
  if [ "$got" = "1/$4/$5" ]; then ok "$1: 1 paste, $4 Enter(s), $5 Tab(s)"; else bad "$1: paste/Enter/Tab $got"; fi
  stopped "$name"
}
moving_case ended 0 'sent the message' 1 0
for case_ in approval-first menu-first bare-first blank-above-first; do moving_case "$case_" 5 'not confirmed' 0 0; done
moving_case exit 5 'codex exited before the message was confirmed' 0 1
for case_ in line-only empty other-entry cut-before older-runs resize blank-block; do moving_case "$case_" 5 'not confirmed' 0 1; done
moving_case approval-after 5 'the text may be lost' 0 1
rs_summary
