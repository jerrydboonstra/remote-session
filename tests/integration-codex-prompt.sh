#!/usr/bin/env bash
# One bracketed paste, ordered confirmation, delayed draws, lost Enter and untouched approval.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
for version in 0.169.0 0.174.0; do
  for kind in ready slow lost approval approval-tricky busy-draft busy-draft-lost; do
    echo "$kind $version" > "$t/how"
    prompt=$'1. Yes, proceed\n2. No\nPress enter to confirm or esc to cancel\nWorked for 5s\nesc to interrupt\nAsk Codex to do anything'
    started demo "$prompt"
    [ "$rc" = 0 ] || printf '  FAIL  prompt detail: %s\n' "${out//$'\n'/ | }"
    [ -f "$t/log/demo/message" ] && [ "$(cat "$t/log/demo/message")" = "$prompt" ] && ok "$kind: one complete message" || bad "$kind: missing/wrong message"
    if [ -f "$t/log/demo/enters" ]; then
      want=1; [[ $kind != *lost ]] || want=2
      [ "$(cat "$t/log/demo/enters")" = "$want" ] && ok "$kind: exactly $want Enter(s)" || bad "$kind: extra or missing Enter"
      if [[ $kind == *lost ]]; then
        python3 - "$t/log/demo/enter_times" <<'PY'
import json, sys
times = json.load(open(sys.argv[1]))
assert len(times) == 2 and times[1] - times[0] >= 2, times
PY
        [ "$?" = 0 ] && ok 'retry waited at least two seconds' || bad 'retry was early'
      fi
    fi
    stopped demo
  done
done
for kind in never-draw never-send; do
  echo "$kind" > "$t/how"
  rs start bad demo --cli codex --mode auto 'Worked for 5s esc to interrupt Ask Codex to do anything'
  [ "$rc" = 5 ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] && ok "$kind: fails instead of mistaking prompt for success" || bad "$kind: $rc: $out"
done
echo ready > "$t/how"
started line 'one line'
stopped line
text=$'stdin message\nsecond line\twith tab'
rs start stdin demo --cli codex --mode auto - <<<"$text"
[ "$rc" = 0 ] && [ -f "$t/log/stdin/message" ] && [ "$(cat "$t/log/stdin/message")" = "$text" ] \
  && ok 'stdin multiline prompt arrives as one message' || bad "stdin prompt: $rc: ${out//$'\n'/ | }"
stopped stdin
rs_summary
