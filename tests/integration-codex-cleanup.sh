#!/usr/bin/env bash
# Session-only cleanup reports a HUP survivor and leaves it alive. The fake exits itself within 60s.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
echo hup > "$t/how"
rs start failed demo --cli codex --mode auto
pid=$(cat "$t/log/failed/pid")
[ "$rc" = 5 ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] && ! tmux has-session -t '=rs-failed' 2>/dev/null \
  && ok 'failed start ends its session and prints the final none line' || bad "failed start: $rc: $out"
grep -q "still running after failed ended:.*$pid (" <<<"$out" && kill -0 "$pid" 2>/dev/null \
  && ok 'failed start reports the HUP survivor without ending it' || bad "survivor: $out"
echo hup-ready > "$t/how"
started stopped
pid=$(cat "$t/log/stopped/pid")
rs stop stopped
[ "$rc" = 0 ] && grep -qF 'stopped stopped (codex session ended)' <<<"$out" && grep -q "still running after stopped ended:.*$pid (" <<<"$out" \
  && kill -0 "$pid" 2>/dev/null && ok 'stop exits 0, lists its survivor and leaves it alive' || bad "stop survivor: $rc: $out"
rs stop stopped
[ "$rc" = 0 ] && grep -q 'was not running' <<<"$out" && kill -0 "$pid" 2>/dev/null \
  && ok 'second stop uses normal missing-session behavior and does not end the survivor' || bad "second stop: $rc: $out"
# a program without its terminal: tmux 3.8a gives its pane no pid, though it isn't dead, so stop can only say it couldn't check it.
# An older tmux removes the pane, or with remain-on-exit keeps it and its pid, so stop lists the program. The program ignores HUP:
# Linux sends one when tmux closes the terminal. It is started as several words, so tmux uses no shell: on a Mac, a pane started
# through bash keeps its terminal open
cat > "$t/no-terminal.py" <<'EOF'
import os, signal, sys, time
signal.signal(signal.SIGHUP, signal.SIG_IGN)
null = os.open(os.devnull, os.O_RDWR)
for fd in (0, 1, 2): os.dup2(null, fd)
with open(sys.argv[1], "w") as f: f.write(str(os.getpid()))
time.sleep(60)
EOF
started detached
tmux set-option -w -t '=rs-detached:' remain-on-exit on
tmux split-window -d -t '=rs-detached:' python3 -I "$t/no-terminal.py" "$t/job.pid"
closed=
for _ in $(seq 1 100); do   # poll until the program has no terminal: ps then gives ? (Linux) or ?? (macOS)
  [ -s "$t/job.pid" ] && [[ $(ps -p "$(cat "$t/job.pid")" -o tty= 2>/dev/null) = '?'* ]] && closed=1 && break; sleep 0.1 # poll
done
panes=$(tmux list-panes -s -t '=rs-detached' -F '#{pane_dead}:#{?pane_pid,pid,}' | tr '\n' ' '); job=$(cat "$t/job.pid")
rs stop detached
unchecked="couldn't check every pane for processes left by detached"; listed="still running after detached ended:.* $job ("
case $panes in
  *' 0: ') want=$unchecked ;;     # 3.8a
  *' 1:pid ') want=$listed ;;     # before 3.7
  *) want="$unchecked\|$listed" ;;   # 3.7 gives 0:pid, and so does a tmux that hasn't seen the terminal close yet
esac
if [ "$rc" = 0 ] && [ -n "$closed" ] && grep -q "$want" <<<"$out" \
  && grep -q "still running after detached ended:.*$(cat "$t/log/detached/pid") (" <<<"$out"; then
  ok "stop doesn't pass over a program without its terminal ($panes)"
else bad "detached: closed '$closed', panes $panes: $rc: $out"; fi
[ -z "$job" ] || kill "$job" 2>/dev/null   # the test's own program; it would end by itself within a minute
touch "$t/release"
for n in failed stopped detached; do
  pid=$(cat "$t/log/$n/pid")
  for _ in $(seq 1 50); do
    st=$(ps -p "$pid" -o stat= 2>/dev/null) || break
    [[ $st != *Z* ]] || break
    sleep 0.1 # poll: only the known fake pid, bounded at five seconds.
  done
done
rs_summary
