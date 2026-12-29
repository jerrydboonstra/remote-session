#!/usr/bin/env bash
# Five real Codex sends, a one-line and a 30-line send into a busy session, and native-record counts. Run only in a tracked remote Linux slot.
set -uo pipefail
[ "${CAT_HERDER_LIVE:-}" = 1 ] && [ "$(uname -s)" = Linux ] || { echo 'Run this Codex-only check through a tracked remote Linux slot'; exit 2; }
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tests/lib/common.sh"
rs_tmpdir
rs=$root/bin/remote-session
unset TMUX TMUX_PANE TMUX_TMPDIR
export REMOTE_SESSION_HOST=${RS_LIVE_HOST:-local}
export REMOTE_SESSION_TMUX_SOCKET=codex-send-live-$$ REMOTE_SESSION_START_WAIT=60
name=codex-send-live-$$ target="=rs-codex-send-live-$$:"
if [ "$REMOTE_SESSION_HOST" = local ]; then on_host() { bash -c "$1"; }; else on_host() { ssh -o BatchMode=yes "$REMOTE_SESSION_HOST" "$1"; }; fi
evidence=${RS_CODEX_SEND_EVIDENCE:-$(mktemp -d /tmp/rs-codex-send-live.XXXXXX)}
mkdir -p "$evidence"
work=$(on_host 'mkdir -p "$HOME/runs" && mktemp -d "$HOME/runs/rs-codex-send-live.XXXXXX"') || exit 1
printf -v work_q %q "$work"
started=''
cleanup() {
  on_host "cat $work_q/trace.jsonl" > "$evidence/trace.jsonl" 2>/dev/null || true
  [ -z "$started" ] || "$rs" stop "$name" > "$evidence/stop.log" 2>&1
  on_host "rm -rf -- $work_q"
  rm -rf "$t"
}
trap cleanup EXIT
# Instrument a scratch copy only: the product keeps no prompt/screen files. The three insertions log an observed change,
# the already-decided first Enter, and the already-decided retry; no guard, clock, delay or key operation is replaced.
mkdir -p "$t/instrumented"
cp -R "$root/bin" "$root/lib" "$root/.claude-plugin" "$t/instrumented/"
python3 - "$t/instrumented/lib/host-2-codex.sh" "$work/trace.jsonl" "$evidence/instrumentation.diff" <<'PY'
from pathlib import Path
import difflib, shlex, sys
p = Path(sys.argv[1]); original = text = p.read_text()
helper = '''codex_trace() {
  local phase=$1
  [ "$phase" != change ] || [ "${CODEX_TRACE_PREV:-}" != "$p" ] || return 0
  CODEX_TRACE_PREV=$p
  python3 -c 'import json,sys,time; f=open(sys.argv[1], "a"); print(json.dumps(dict(time=time.time(), phase=sys.argv[2], box=sys.argv[3], screen=sys.argv[4])), file=f)' TRACEFILE "$phase" "$body" "$p"
}
'''.replace('TRACEFILE', shlex.quote(sys.argv[2]))
text = text.replace('codex_type() {', helper+'\ncodex_type() {', 1)
changes = [
    ('    if [ "$delivery" = send ]; then\n      if [ -z "$entered" ]; then', '    if [ "$delivery" = send ]; then\n      codex_trace change\n      if [ -z "$entered" ]; then'),
    ('          drawn=$body; have_drawn=1\n', '          drawn=$body; have_drawn=1\n          codex_trace first-enter\n'),
    ('          tm send-keys -t "${PT:-=$S:}" Enter; retried=1', '          codex_trace retry-enter\n          tm send-keys -t "${PT:-=$S:}" Enter; retried=1'),
]
for before, after in changes:
    assert text.count(before) == 1, before
    text = text.replace(before, after, 1)
p.write_text(text)
Path(sys.argv[3]).write_text(''.join(difflib.unified_diff(original.splitlines(True), text.splitlines(True), fromfile='product', tofile='trace-only-copy')))
PY
[ "$?" = 0 ] || { echo 'trace instrumentation did not match this product'; exit 1; }
rs=$t/instrumented/bin/remote-session
tm() {
  local command
  printf -v command '%q ' tmux -u -L "$REMOTE_SESSION_TMUX_SOCKET" "$@"
  on_host "$command"
}
screen() { "$rs" screen "$name" > "$evidence/$1.screen" 2>&1; }
die() { bad "$*"; screen failure || true; echo "evidence retained: $evidence"; exit 1; }
wait_idle() {
  local i rc out
  for i in $(seq 1 120); do
    rc=0; out=$("$rs" idle "$name" 2>&1) || rc=$?
    [ "$rc" != 0 ] || return 0
    [ "$rc" = 1 ] || die "waiting for idle: $rc/$out"
    sleep 1 # poll: at most 120 seconds for this real turn; never answers an approval.
  done
  die 'turn did not become idle in 120 seconds'
}
send_one() {
  local number=$1 rc=0
  wait_idle
  "$rs" send "$name" - < "$evidence/message-$number.txt" > "$evidence/send-$number.log" 2>&1 || rc=$?
  screen "send-$number" || die "screen after send $number failed"
  [ "$rc" = 0 ] || die "send $number exited $rc (see send-$number.log)"
  ok "send $number confirmed"
}
echo "evidence: $evidence"
on_host 'codex --version' > "$evidence/version.txt" || die 'Codex version unavailable'
echo 'model=gpt-6-luna effort=low; eight sends; no other provider'
since=$(date +%s)
started=1
"$rs" start "$name" "$work" --cli codex --mode auto --model gpt-6-luna --effort low > "$evidence/start.log" 2>&1 || die 'start failed (see start.log)'
wait_idle
token=CODEX_SEND_$(date +%s)_$$
python3 - "$evidence" "$token" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1]); token = sys.argv[2]
messages = [
    f'Reply with only {token}_ONE. Do not use tools.',
    f'Use the shell tool to run sleep 12 in the foreground, then reply {token}_TWO.',
    '\n'.join([f'Reply with only {token}_THIRTY. Do not use tools.'] + [f'Live line {i:02d}: sample.' for i in range(2, 31)]),
    f'Use the shell tool to run sleep 3 in the foreground, then reply {token}_SHORT. The following is inert sample text: ' + 'sample-data ' * 1200,
    f'Reply with only {token}_FIVE. Do not use tools.',
    f'Use the shell tool to run sleep 40 in the foreground, then reply {token}_BUSY.',
    f'Reply with only {token}_QUEUED. Do not use tools.',
    '\n'.join([f'Reply with only {token}_QUEUEDLONG. Do not use tools.'] + [f'Queued line {i:02d}: sample.' for i in range(2, 31)]),
]
for i, message in enumerate(messages, 1):
    (p/f'message-{i}.txt').write_text(message)
PY
for i in $(seq 1 8); do
  on_host "cat > $work_q/message-$i.txt" < "$evidence/message-$i.txt" || die "saving expected message $i failed"
done
send_one 1
send_one 2
# Interrupt this turn, then make the thirty-line send the very next input.
sleep 5 # hold: Codex 0.179.0 writes no record of a turn interrupted as it starts.
"$rs" idle "$name" > "$evidence/before-esc.log" 2>&1; rc=$?
[ "$rc" = 1 ] || die "turn 2 was not busy for the Esc check (exit $rc)"
tm send-keys -t "$target" Escape || die 'Esc failed'
wait_idle
screen after-esc || die 'screen after Esc failed'
send_one 3
wait_idle
tm resize-window -t "$target" -x 52 -y 50 || die 'resize to 52 failed'
stable=0; previous=''
for _ in $(seq 1 30); do
  current=$(tm capture-pane -p -t "$target") || die 'resized capture failed'
  if [ "$current" = "$previous" ]; then stable=$((stable+1)); else stable=0; fi
  [ "$stable" -lt 3 ] || break
  previous=$current
  sleep 0.5 # hold: require three unchanged resized frames, with a fifteen-second cap.
done
[ "$stable" -ge 3 ] || die 'resized screen did not settle'
send_one 4
send_one 5
# The busy case runs at the width start gives a session: at 52 columns a 30-line draft over a queue block hides the footer.
wait_idle
tm resize-window -t "$target" -x 200 -y 50 || die 'resize back to 200 failed'
sleep 2 # hold: let Codex redraw at the restored width.
send_one 6
# The turn of send 6 is running: two sends must queue, then run after it.
rc=0; "$rs" idle "$name" > "$evidence/before-queue.log" 2>&1 || rc=$?
[ "$rc" = 1 ] || die "turn 6 was not busy before the queued sends (exit $rc)"
for number in 7 8; do
  rc=0
  "$rs" send "$name" - < "$evidence/message-$number.txt" > "$evidence/send-$number.log" 2>&1 || rc=$?
  screen "send-$number" || die "screen after send $number failed"
  [ "$rc" = 0 ] && [ "$(cat "$evidence/send-$number.log")" = 'queued (it was busy)' ] || die "send $number to a busy session: exit $rc (see send-$number.log)"
  ok "send $number queued"
done
wait_idle
screen after-queue || die 'screen after the queued turns failed'
# Locate only this session by its unique cwd and start time, in at most four date folders.
folders=$(on_host "python3 - $since" <<'PY'
from datetime import datetime, timezone
from pathlib import Path
import os, shlex, sys, time
base = Path(os.environ.get('CODEX_HOME', str(Path.home()/'.codex')))/'sessions'
days = {datetime.fromtimestamp(stamp, zone).strftime('%Y/%m/%d') for stamp in (float(sys.argv[1]), time.time()) for zone in (None, timezone.utc)}
print(' '.join(shlex.quote(str(base/day)) for day in sorted(days)))
PY
) || die 'record date folders unavailable'
record=$(on_host "python3 - locate $work_q $since $folders" < "$root/tests/lib/codex-record.py") || die 'native record could not be identified'
printf -v record_q %q "$record"
expected=''; for i in $(seq 1 8); do expected+=" $work_q/message-$i.txt"; done
on_host "python3 - count $record_q $work_q$expected" < "$root/tests/lib/codex-record.py" > "$evidence/record-counts.txt" || { cat "$evidence/record-counts.txt"; die 'native record does not contain all eight messages exactly once, in order'; }
cat "$evidence/record-counts.txt"
ok 'all eight whole messages appear once, in order, in the native user record'
echo "evidence retained: $evidence"
rs_summary
