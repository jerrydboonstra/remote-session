#!/usr/bin/env bash
# Real caller/host and an offline Codex terminal: routing, lock scope, exact-once delivery and conservative confirmation.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
fixtures=$root/tests/fixtures-codex/0.174.0
mkdir -p "$t/control"
started send
control() {
  local kind=$1 screen=${2:-} i
  python3 - "$t/control/send.json" "$kind" "$screen" <<'PY'
import json, os, sys, time
from pathlib import Path
p = Path(sys.argv[1])
settings = {'kind': sys.argv[2], 'nonce': time.monotonic_ns()}
if sys.argv[3]:
    settings['screen'] = sys.argv[3]
p.with_suffix('.tmp').write_text(json.dumps(settings))
os.replace(p.with_suffix('.tmp'), p)
PY
  for i in $(seq 1 50); do
    cmp -s "$t/control/send.json" "$t/log/send/control-applied" && return 0
    sleep 0.1 # poll: at most five seconds for the offline peer's control acknowledgment.
  done
  bad "control not applied: $kind"
}
number() { if [ -f "$t/log/send/$1" ]; then cat "$t/log/send/$1"; else echo 0; fi; }
count_messages() { python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))))' "$t/log/send/messages.json"; }
send_check() {
  local label=$1 text=$2 want=$3 pasted=$4 entered=$5 received=$6 pattern=${7:-} p e m
  p=$(number paste-count); e=$(number enters); m=$(count_messages)
  send_started=$(date +%s)
  rs send send "$text"
  send_elapsed=$(( $(date +%s)-send_started ))
  [ "$rc" = "$want" ] && ok "$label: exit $want" || bad "$label: wanted $want, got $rc: $out"
  [ "$(( $(number paste-count)-p ))" = "$pasted" ] && ok "$label: $pasted paste(s)" || bad "$label: wrong paste count"
  [ "$(( $(number enters)-e ))" = "$entered" ] && ok "$label: $entered Enter(s)" || bad "$label: wrong Enter count"
  [ "$(( $(count_messages)-m ))" = "$received" ] && ok "$label: $received received message(s)" || bad "$label: wrong receipt count"
  [ -z "$pattern" ] || { grep -qF -- "$pattern" <<<"$out" && ok "$label: diagnostic" || bad "$label: missing '$pattern': $out"; }
}
control send-ready
send_check 'idle delivery' hello 0 1 1 1
control send-lost
send_check 'first Enter lost' 'retry once' 0 1 2 1
control send-never
send_check 'both Enters lost' 'stay in box' 5 1 2 0 'not confirmed: the text is still in the box'
control send-no-line
send_check 'box empties without a sent line' unseen 5 1 1 0 'not confirmed: the box is empty; read the screen before sending again'
for changed in approval menu text count; do
  control "send-change-$changed"
  # Approval after our first Enter is sufficient proof; no second Enter may answer it.
  want=5; [ "$changed" != approval ] || want=0
  received=0; [ "$changed" != approval ] || received=1
  pattern='not confirmed: the screen shows something else; read it before sending again'
  [ "$changed" != approval ] || pattern=''
  send_check "draft becomes $changed before retry" 'do not retry different text' "$want" 1 1 "$received" "$pattern"
done
control send-mixed
send_check 'private words appear before first Enter' hello 5 1 0 0 'not confirmed: the screen shows something else'
control send-busy-draft
send_check 'busy while our draft remains' hello 5 1 0 0 'not confirmed: the text is still in the box'
control send-busy-after-enter
send_check 'busy after Enter while draft remains' hello 5 1 1 0 'not confirmed: the text is still in the box'
control send-hint-delay
send_check 'queue hint disappears before first Enter' hello 0 1 1 1
python3 - "$t/log/send" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
assert json.loads((p/'enter_times').read_text())[-1] - float((p/'paste-time').read_text()) >= 3
PY
[ "$?" = 0 ] && ok 'no Enter while queue hint was present' || bad 'Enter arrived before queue hint disappeared'
control send-hint-forever
send_check 'queue hint never disappears' hello 5 1 0 0 'not confirmed: the text is still in the box'
control send-approval-before-enter
send_check 'approval before first Enter' hello 5 1 0 0 'not confirmed: the screen shows something else'

for state in busy approval typed dialog; do
  case $state in
    busy) path=$fixtures/busy-200.screen; want=5; words='is busy; wait for idle, then send' ;;
    approval) path=$fixtures/approval-52.screen; want=5; words=permission ;;
    typed) path=$fixtures/unsent-200.screen; want=5; words=draft ;;
    dialog) path=$fixtures/hooks-52.screen; want=9; words=dialog ;;
  esac
  control send-ready "$path"
  send_check "$state refuses before typing" hello "$want" 0 0 0 "$words"
done
printf '%s\n' '› café ✓' '  GPT-6-Luna low · ~/demo' > "$t/private-screen"
control send-ready "$t/private-screen"
send_check 'typed draft reports characters' hello 5 0 0 0 '6 characters'
if grep -qF 'café' <<<"$out"; then bad 'typed refusal exposed draft text'; else ok 'typed refusal hides draft text'; fi
LC_ALL=C send_check 'C locale typed draft reports characters' hello 5 0 0 0 '6 characters'
if grep -qF 'café' <<<"$out"; then bad 'C locale typed refusal exposed draft text'; else ok 'C locale typed refusal hides draft text'; fi
control send-ready "$fixtures/unsent-shortened-200.screen"
send_check 'short form reports its N' hello 5 0 0 0 '14485 characters'
LC_ALL=C send_check 'C locale short form reports its N' hello 5 0 0 0 '14485 characters'
control send-ready
rs send absent hello
[ "$rc" = 5 ] && ok 'missing send keeps code 5' || bad "missing send: $rc/$out"
for text in ' ' $'\t\n ' '/help' $' \n /help' '!pwd' $'\t!pwd' $'has\033escape'; do
  send_check 'plain-text validation' "$text" 64 0 0 0
done
control send-ready
rs send send - <<'TEXT'
stdin first line
stdin second line
TEXT
stdin_check=0
python3 - "$t/log/send/messages.json" <<'PY' || stdin_check=$?
import json,sys
messages = json.load(open(sys.argv[1]))
assert messages and messages[-1] == 'stdin first line\nstdin second line'
PY
[ "$rc" = 0 ] && [ "$stdin_check" = 0 ] && ok 'stdin arrives as one complete message' || bad "stdin send: $rc/$out"
printf '%s\n' '› old message' '• old answer' '────────────────────────────────────────────────────' '› Ask Codex to do anything' '────────────────────────────────────────────────────' 'GPT-6-Luna low · ~/demo' > "$t/old-message.screen"
control send-old-notice "$t/old-message.screen"
send_check 'old matching line and changed status prove nothing' 'old message' 5 1 1 0 'not confirmed: the box is empty'

for width in 52 200; do
  tmux resize-window -t '=rs-send:' -x "$width" -y 50
  control send-ready
  for text in $'line one\nline two' $'\n\nfirst nonblank\nsecond' 'a first line longer than fifty two columns keeps matching only as far as the pane can draw'; do
    send_check "multiline/wrapped $width" "$text" 0 1 1 1
  done
  send_check "repeat text $width" repeat 0 1 1 1
  send_check "same text again $width" repeat 0 1 1 1
  text=$(printf 'Capture line %02d\n' {1..30})
  send_check "thirty lines $width" "$text" 0 1 1 1
  control send-footerless
  send_check "own footerless draft after paste $width" "$text" 0 1 1 1
  control send-ready
  send_check "quoted queue hint $width" $'quoted hint\ntab to queue message' 0 1 1 1
  text="Reply with only CAPTURE_SHORT. Do not use tools. The following is inert sample text: $(printf 'sample-data %.0s' {1..1200})"
  control send-scrolled-busy
  send_check "shortened paste busy for one second $width" "$text" 0 1 1 1
  control send-scrolled
  send_check "shortened paste no busy frame $width" "$text" 5 1 1 1 'not confirmed: the box is empty'
done
tmux resize-window -t '=rs-send:' -x 200 -y 50
control send-ready "$fixtures/unsent-footer-idle-30-lines-52.screen"
rs idle send
[ "$rc/$out" = 6/typed ] && ok 'footerless draft is typed through idle' || bad "footerless idle: $rc/$out"
send_check 'footerless draft refuses untouched' hello 5 0 0 0 draft
control send-too-tall
send_check 'draft beginning clipped off screen' hello 5 1 0 0 'not confirmed: the screen shows something else'

# Read cost uses the actual base reader and process/pane commands, with no ready recheck or 0.1-second poll sleep included.
control send-ready
. "$root/lib/host-2-codex.sh"
S=rs-send
tm() { tmux -u "$@"; }
pane() { tm capture-pane -p -t '=rs-send:'; }
began=$(codex_millis)
for _ in $(seq 1 10); do codex_idle_read >/dev/null || bad 'benchmark read failed'; done
elapsed=$(( $(codex_millis)-began ))
control send-exit
send_check 'process exits after paste' hello 5 1 0 0 'codex exited before the message was confirmed'
[ "$send_elapsed" -lt 10 ] && ok 'process exit fails well before twenty seconds' || bad "process exit took $send_elapsed seconds"
send_check 'exited session refuses' hello 5 0 0 0 exited
stopped send
printf 'READ COST: ten real process/pane/state reads passed in %s ms; mean %s ms; polling adds 100 ms after each read\n' "$elapsed" "$((elapsed/10))"
rs_summary
