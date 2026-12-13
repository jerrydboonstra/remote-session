#!/usr/bin/env bash
# Codex-only state proof. Run externally through a tracked remote slot; starts no other provider.
set -uo pipefail
[ "${CAT_HERDER_LIVE:-}" = 1 ] || { echo 'Run this Codex-only check through a remote test slot'; exit 2; }
. "$(dirname "$0")/../lib/common.sh"
unset TMUX
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/lib/host-2-codex.sh"
rs_tmpdir tmux
rs=$root/bin/remote-session
export REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/runs REMOTE_SESSION_TMUX_SOCKET=codex-state-live
evidence=${RS_CODEX_STATE_EVIDENCE:-$(mktemp -d /tmp/rs-codex-state-evidence.XXXXXX)}
mkdir -p "$t/runs/work" "$t/runs/approval" "$evidence"
names=(codex-state-work codex-state-approval)
cleanup() {
  local n
  for n in "${names[@]}"; do "$rs" stop "$n" >/dev/null 2>&1 || true; done
  rs_tmux_end codex-state-live
  rm -rf "$t"
}
trap cleanup EXIT
save_screen() {
  python3 - "$1" "$2" "$t" "$HOME" <<'PY'
from pathlib import Path
import sys
text=Path(sys.argv[1]).read_text()
for old,new in [(sys.argv[3], '/tmp/demo'), (sys.argv[4], '/home/demo')]:
    text=text.replace(old,new)
text='\n'.join('' if 'weekly limit' in line else line.rstrip() for line in text.splitlines())+'\n'
Path(sys.argv[2]).write_text(text)
PY
}
past_minute() {
  python3 - "$1" <<'PYTIME'
import re,sys
from pathlib import Path
for line in Path(sys.argv[1]).read_text().splitlines():
    match=re.match(r"\s*•.*?\(([^()]*) • esc to interrupt\)",line)
    if match:
        parts=re.findall(r"(\d+)\s*([hms])",match[1])
        if parts and sum(int(n)*{'h':3600,'m':60,'s':1}[u] for n,u in parts)>60:
            sys.exit(0)
sys.exit(1)
PYTIME
}
observe() {
  local n=$1
  word=$("$rs" idle "$n" 2>"$t/idle.err"); result=$?
  printf 'poll: %ss %s code=%s word=%s\n' "$(( $(date +%s)-began ))" "$n" "$result" "$word"
  [ ! -s "$t/idle.err" ] || cat "$t/idle.err"
}
echo "evidence: $evidence"
codex --version > "$evidence/version.txt"
printf 'columns=200 lines=50; tmux capture-pane -p; scratch/home paths replaced; quota-warning lines removed; trailing padding trimmed\n' > "$evidence/provenance.txt"
began=$(date +%s)
prompt='Use the shell tool to run sleep 85. Wait for the command to finish, then reply with the single word done. Do not run it in the background.'
"$rs" start codex-state-work "$t/runs/work" --cli codex --mode auto --model gpt-6-luna --effort low "$prompt" > "$t/start.log" 2>&1 & starter=$!
# Observe startup concurrently so the first two seconds are available before start returns.
footer='' turn_seen=0
for _ in $(seq 1 100); do
  now=$(codex_millis)
  [ "$turn_seen" = 0 ] || [ "$((now-turn_seen))" -lt 3000 ] || break
  if tmux -u -L codex-state-live capture-pane -p -t '=rs-codex-state-work:' > "$t/early.screen" 2>/dev/null; then
    if grep -qF 'Use the shell tool to run sleep 85' "$t/early.screen"; then
      [ "$turn_seen" != 0 ] || turn_seen=$now
      if [ "$(codex_screen < "$t/early.screen")" = busy ] && ! grep -qE '[(\[].*esc to interrupt' "$t/early.screen"; then
        save_screen "$t/early.screen" "$evidence/busy-footer-200.screen"; footer=1; break
      fi
    fi
  fi
  sleep 0.2 # poll: at most 3 seconds from the prompt draw, 20 seconds including startup.
done
start_rc=0; wait "$starter" || start_rc=$?
cat "$t/start.log"
[ "$start_rc" = 0 ] || { bad "start: $start_rc"; rs_summary; exit 1; }
observe codex-state-work
[ "$word/$result" = busy/1 ] && ok 'busy immediately after start returns' || bad 'not busy after start'
[ -n "$footer" ] && ok 'saved real footer-only busy capture' || echo 'LIMITATION: no real footer-only frame seen; retain the labelled hand-made contract case'
minute='' finished=''
for _ in $(seq 1 180); do
  elapsed=$(( $(date +%s)-began ))
  observe codex-state-work
  if [ -z "$minute" ] && [ "$word/$result" = busy/1 ]; then
    "$rs" screen codex-state-work > "$t/minute.screen"
    if past_minute "$t/minute.screen"; then
    save_screen "$t/minute.screen" "$evidence/busy-minute-200.screen"; minute=1
    printf 'past-minute capture: %ss since launch, working banner past 60s\n' "$elapsed"
    fi
  fi
  if [ "$word/$result" = idle/0 ]; then finished=1; break; fi
  [ "$word/$result" = busy/1 ] || { bad "unexpected long-turn state $word/$result"; break; }
  sleep 1 # poll: at most 180 seconds for the long turn.
done
[ -n "$minute" ] && ok 'busy past one minute with real capture' || bad 'past-minute busy not observed'
[ -n "$finished" ] && ok 'long turn then became idle' || bad 'long turn did not become idle'
# Explicitly request a harmless command through the provider approval interface.
prompt='Call exec_command to run pwd with sandbox_permissions=require_escalated and justification="Codex live approval-state test". Request approval before running it. Do not use any other command or run without escalation.'
"$rs" start codex-state-approval "$t/runs/approval" --cli codex --mode default --model gpt-6-luna --effort low "$prompt" > "$t/approval.log" 2>&1
approval_rc=$?; cat "$t/approval.log"
[ "$approval_rc" = 0 ] || bad "approval start: $approval_rc"
permission=''
for _ in $(seq 1 60); do
  observe codex-state-approval
  if [ "$word/$result" = permission/2 ]; then
    "$rs" screen codex-state-approval > "$t/approval.screen"
    save_screen "$t/approval.screen" "$evidence/approval-200.screen"; permission=1; break
  fi
  sleep 1 # poll: at most 60 seconds for approval, without answering it.
done
[ -n "$permission" ] && ok 'approval reads permission' || bad 'approval was not observed'
# Quit the finished Codex itself, leaving its marked session and shell present.
tmux -u -L codex-state-live send-keys -t '=rs-codex-state-work:' -l /quit
# Wait for the slash-command draft to draw before Enter, then retry once only if that draft remains.
quit_drawn=''
for _ in $(seq 1 30); do
  tmux -u -L codex-state-live capture-pane -p -t '=rs-codex-state-work:' > "$t/quit.screen"
  if grep -qE '^› /quit[[:space:]]*$' "$t/quit.screen"; then quit_drawn=1; break; fi
  sleep 0.1 # poll: at most 3 seconds for the draft.
done
[ -n "$quit_drawn" ] || bad 'quit draft never drew'
tmux -u -L codex-state-live send-keys -t '=rs-codex-state-work:' Enter
sleep 0.5 # hold: give the command a draw before deciding whether Enter was lost.
tmux -u -L codex-state-live capture-pane -p -t '=rs-codex-state-work:' > "$t/quit.screen"
if grep -qE '^› /quit[[:space:]]*$' "$t/quit.screen"; then
  tmux -u -L codex-state-live send-keys -t '=rs-codex-state-work:' Enter
fi
exited=''
for _ in $(seq 1 30); do
  observe codex-state-work
  if [ "$word/$result" = exited/3 ]; then exited=1; break; fi
  sleep 0.2 # poll: at most 6 seconds for Codex to quit.
done
[ -n "$exited" ] && ok 'quit Codex reads exited' || bad 'quit did not read exited'
printf 'evidence retained: %s\n' "$evidence"
rs_summary
