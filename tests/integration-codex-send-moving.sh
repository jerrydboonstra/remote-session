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
rs_summary
