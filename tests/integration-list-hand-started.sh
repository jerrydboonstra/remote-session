#!/usr/bin/env bash
# shellcheck disable=SC1091,SC2015,SC2154  # the sourced helpers define t, out, rc and state; `&& ok || bad` is this folder's idiom
# integration-list-hand-started.sh: `list` also prints one line, `<tmux name> hand-started claude|codex`, for each tmux session on a
# server it scans that it shows no other line for and that runs Claude Code or Codex in any pane (as the pane's own program, below
# its shell, or in a second pane). The scanned servers are the chosen one and each one tmux-socket-also names (tmux's default only
# when the file names it); a name's space and | print as ?; a session running neither prints nothing; a dead pane, alone or
# beside a running one, adds no line and no warning; stop, send and the lines list printed before stay as they were. Fake claude
# and codex, throwaway tmux servers. Usage: tests/integration-list-hand-started.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
trap 'touch "$t/release"; rs_tmux_end default alt chosen; rm -rf "$t"' EXIT
rs_claude_copy sleep "$t/runtime/claude"
claude=$t/runtime/claude
cfg=$HOME/.config/remote-session
mkdir -p "$cfg"
# wait_list <regex>: list prints a line matching the grep -E regex within about 10 s (the processes need a moment to show)
wait_list() {
  for _ in $(seq 100); do rs list; grep -qE "$1" <<<"$out" && return 0; sleep 0.1; done # poll: the fake programs need a moment to show in the process table
  bad "list never showed $1: $out"; return 1
}
fake_codex() { # <tmux session name> <log name> [exec]: Codex below the pane's shell, or as the pane's own program with exec
  tmux -u new-session -d -s "$1" -x 200 -y 50 "RS_EVENTS=$(printf %q "$state/$2.events") ${3:+exec }$(printf %q "$t/bin/codex"); sleep 600"
  rs_wait_file "$t/log/$2/pid"
}

echo "== a session of ours first, so the lines list printed before can be compared"
started marked
rs list
before=$out
[ "$rc" = 0 ] && [ "$before" = 'marked codex' ] && ok "list shows only our own session" || bad "baseline list: $rc: $before"

echo "== 1: Claude as the pane's own program, below its shell and in a second pane; Codex below its shell"
tmux -u new-session -d -s own -x 200 -y 50 "exec $claude 600"
tmux -u new-session -d -s below -x 200 -y 50 "$claude 600 & wait"
tmux -u new-session -d -s second -x 200 -y 50 'sleep 600'
tmux -u split-window -t '=second:' "exec $claude 600"
tmux -u new-session -d -s idle -x 200 -y 50 'sleep 600'
fake_codex hcodex cx
fake_codex cown cxo exec
tmux -u new-session -d -s csecond -x 200 -y 50 'sleep 600'
tmux -u split-window -t '=csecond:' "RS_EVENTS=$(printf %q "$state/cxs.events") exec $(printf %q "$t/bin/codex")"
rs_wait_file "$t/log/cxs/pid"
for n in own below second; do
  wait_list "^$n hand-started claude\$"
  grep -qxF "$n hand-started claude" <<<"$out" && ok "$n: hand-started claude" || bad "$n has no hand-started claude line: $out"
done
for n in hcodex cown csecond; do
  wait_list "^$n hand-started codex\$"
  grep -qxF "$n hand-started codex" <<<"$out" && ok "$n: hand-started codex" || bad "$n: $out"
done
[ "$rc" = 0 ] && ok "list exits 0" || bad "list exit $rc"

echo "== 3: a session that runs neither prints nothing; 6: the earlier lines are byte for byte as before"
grep -q '^idle' <<<"$out" && bad "idle got a line: $out" || ok "idle prints nothing"
[ "$(grep -v ' hand-started ' <<<"$out")" = "$before" ] && ok "the lines printed before are unchanged" || bad "earlier lines changed: $out"

echo "== both programs in one session: claude wins, one line; a pane whose program ended prints nothing and no warning"
tmux -u new-session -d -s both -x 200 -y 50 "RS_EVENTS=$(printf %q "$state/cxb.events") exec $(printf %q "$t/bin/codex")"
rs_wait_file "$t/log/cxb/pid"
tmux -u split-window -t '=both:' "exec $claude 600"
tmux -u new-session -d -s dead -x 200 -y 50 'sleep 600'
tmux -u set-option -t '=dead:' remain-on-exit on
tmux -u respawn-pane -k -t '=dead:' true
wait_list '^both hand-started claude$'
[ "$(grep -c '^both ' <<<"$out")" = 1 ] && ok "both: one line, claude" || bad "both: $out"
for _ in $(seq 100); do [ "$(tmux -u list-panes -t '=dead:' -F '#{pane_dead}')" = 1 ] && break; sleep 0.1; done # poll: the pane's program needs a moment to end
rs list
grep -q '^dead ' <<<"$out" && bad "dead got a line: $out" || ok "a dead pane prints nothing"
grep -q "couldn't be read" <<<"$out" && bad "a dead pane got a warning: $out" || ok "a dead pane gets no warning"
tmux -u kill-session -t '=dead'; tmux -u kill-session -t '=both'

echo "== a dead pane beside a running claude: the session still gets its line, and no warning"
# the dead pane comes first, so its empty pid (tmux 3.8a) would lead the list of roots
tmux -u new-session -d -s mixed -x 200 -y 50 'sleep 600'
tmux -u set-option -t '=mixed:' remain-on-exit on
tmux -u split-window -t '=mixed:' "exec $claude 600"
p0=$(tmux -u list-panes -t '=mixed:' -F '#{pane_id}' | head -n 1)
tmux -u respawn-pane -k -t "$p0" true
for _ in $(seq 100); do [ "$(tmux -u display-message -p -t "$p0" '#{pane_dead}')" = 1 ] && break; sleep 0.1; done # poll: the pane's program needs a moment to end
# read in list-panes -s order, as codex_snapshot reads them: the first pane must be the dead one, or nothing here is tested
[ "$(tmux -u list-panes -s -t '=mixed:' -F '#{pane_dead}' | head -n 1)" = 1 ] && ok "mixed: its first pane is dead" || bad "mixed: the first pane is not dead: $(tmux -u list-panes -s -t '=mixed:' -F '#{pane_dead} #{pane_pid}')"
wait_list '^mixed hand-started claude$'
grep -q '^mixed hand-started claude$' <<<"$out" && ok "mixed: one line, claude" || bad "mixed: no line for the running claude: $out"
grep -q "couldn't be read" <<<"$out" && bad "mixed got a warning: $out" || ok "mixed gets no warning"
tmux -u kill-session -t '=mixed'

echo "== 4: a space and a | in a name print as ?, one field a line"
tmux -u new-session -d -s 'sp ace' -x 200 -y 50 "exec $claude 600"
tmux -u new-session -d -s 'pi|pe' -x 200 -y 50 "exec $claude 600"
wait_list '^pi\?pe hand-started claude$'
grep -qxF 'sp?ace hand-started claude' <<<"$out" && ok "a space prints as ?" || bad "space: $out"
grep -qxF 'pi?pe hand-started claude' <<<"$out" && ok "a | prints as ?" || bad "pipe: $out"
tmux -u kill-session -t '=sp ace'; tmux -u kill-session -t '=pi|pe'

echo "== a --tmux-name session keeps its one line and gets no hand-started line"
started tnm --tmux-name tnmtmux
rs list
[ "$rc" = 0 ] && grep -qxF 'tnmtmux codex' <<<"$out" && ok "listed under its tmux name" || bad "tnmtmux: $rc: $out"
[ "$(grep -c '^tnmtmux ' <<<"$out")" = 1 ] && ok "one line for tnmtmux, not hand-started" || bad "the --tmux-name session got a second line: $out"
stopped tnmtmux

check_missing() {
  local label=$1 want=$2 stdout=$3 stderr=$4
  shift 4
  "$root/bin/remote-session" "$@" > "$t/out" 2> "$t/err"; rc=$?
  printf '%s' "$stdout" > "$t/expected-out"
  printf '%s' "$stderr" > "$t/expected-err"
  if [ "$rc" = "$want" ] && cmp -s "$t/expected-out" "$t/out" && cmp -s "$t/expected-err" "$t/err"; then
    ok "$label: exit $want and exact stdout and stderr"
  else
    bad "$label: exit $rc, stdout: $(cat "$t/out"), stderr: $(cat "$t/err")"
  fi
}
echo "== the tmux name of a session started by remote-session gets no explanation"
check_missing "idle rs-marked" 4 $'missing\n' "" idle rs-marked
check_missing "screen rs-marked" 5 "" $'remote-session: rs-marked is missing\n' screen rs-marked
check_missing "send rs-marked" 5 "" $'remote-session: rs-marked is missing\n' send rs-marked hello
check_missing "stop rs-marked" 0 $'rs-marked was not running\n' "" stop rs-marked
tmux -u has-session -t '=rs-marked' 2>/dev/null && ok "rs-marked is still running" || bad "rs-marked was ended"

echo "== 6: screen, send and stop explain the miss and leave the hand-started pane alone"
explanation="remote-session: no session rs-own; a tmux session named own runs on tmux's default server, but remote-session didn't start it, so it is left alone"
tmux -u capture-pane -p -t '=own:' > "$t/before" || exit 2
for command in screen send; do
  args=("$command" own)
  if [ "$command" = send ]; then args+=(hello); fi
  check_missing "$command own" 5 "" "$explanation"$'\nremote-session: own is missing\n' "${args[@]}"
done
check_missing "stop without events" 0 $'own was not running\n' "$explanation"$'\n' stop own
: > "$state/own.events" || exit 2
check_missing "stop with old events" 0 $'own was not running\n' "$explanation"$'\n' stop own
tmux -u capture-pane -p -t '=own:' > "$t/after" || exit 2
if cmp -s "$t/before" "$t/after"; then
  ok "the hand-started pane is unchanged"
else
  bad "the hand-started pane changed"
fi
tmux -u has-session -t '=own' 2>/dev/null && ok "own is still running" || bad "own was ended"
rs list
grep -qxF 'own hand-started claude' <<<"$out" && ok "list never adopted it" || bad "own after stop and send: $out"

echo "== a missing name or a prefix alone earns no explanation"
tmux -u new-session -d -s near-extra 'sleep 600' || exit 2
for name in absent near; do
  check_missing "screen $name" 5 "" "remote-session: $name is missing"$'\n' screen "$name"
  check_missing "send $name" 5 "" "remote-session: $name is missing"$'\n' send "$name" hello
  check_missing "stop $name" 0 "$name was not running"$'\n' "" stop "$name"
done
tmux -u kill-session -t =near-extra || exit 2
tmux -u new-session -d -s rs-gone 'sleep 600' || exit 2
check_missing "idle rs-gone" 4 $'missing\n' \
  "remote-session: no session rs-rs-gone; a tmux session named rs-gone runs on tmux's default server, but remote-session didn't start it, so it is left alone"$'\n' idle rs-gone
check_missing "idle exited" 3 $'exited\n' "" idle gone
check_missing "send exited" 5 "" $'remote-session: gone is exited\n' send gone hello
tmux -u kill-session -t =rs-gone || exit 2

echo "== a process list that can't be read: no line, a warning, the exit code as before"
stopped marked
printf '#!/bin/sh\nexit 1\n' > "$t/bin/ps"; chmod +x "$t/bin/ps"
rs list
rm -f "$t/bin/ps"
grep -qE ' hand-started (claude|codex)' <<<"$out" && bad "a line printed with no process list: $out" || ok "no hand-started line"
grep -q "remote-session: own: hand-started session's processes couldn't be read" <<<"$out" && ok "a warning names the session" || bad "no warning: $out"
[ "$rc" = 0 ] && ok "exit 0 as before" || bad "exit $rc"

echo "== 5 and 2: a socket is set; tmux-socket-also names the other server, not the default one"
for n in own below second idle hcodex cown csecond; do tmux -u kill-session -t "=$n" 2>/dev/null; done
tmux -u -L chosen new-session -d -s ch -x 200 -y 50 "exec $claude 600"
tmux -u -L alt new-session -d -s al -x 200 -y 50 "exec $claude 600"
tmux -u -L alt new-session -d -s rs-bare -x 200 -y 50 "exec $claude 600"
tmux -u new-session -d -s df -x 200 -y 50 "exec $claude 600"
sock() { REMOTE_SESSION_TMUX_SOCKET=chosen rs list; }
for _ in $(seq 100); do sock; grep -q '^ch hand-started' <<<"$out" && break; sleep 0.1; done # poll: the new tmux server and its program need a moment
[ "$out" = 'ch hand-started claude' ] && ok "no file: the chosen server only, as its other lines carry no note" || bad "no file: $out"
printf 'alt\n' > "$cfg/tmux-socket-also"
sock
[ "$(sort <<<"$out")" = "$(printf '%s\n' 'al hand-started claude (alt socket)' 'ch hand-started claude (chosen socket)' 'rs-bare hand-started claude (alt socket)')" ] &&
  ok "the file names alt: its sessions show, an rs- one with no records of ours too, the default server's does not" || bad "alt: $out"
printf 'alt\ndefault\n' > "$cfg/tmux-socket-also"
sock
grep -qxF 'df hand-started claude (default socket)' <<<"$out" && ok "naming default scans it" || bad "default: $out"
[ "$(grep -c '^df ' <<<"$out")" = 1 ] && ok "once" || bad "df more than once: $out"

echo "== an rs- session with records of ours on another server gets its own line only"
REMOTE_SESSION_TMUX_SOCKET=alt started recs
sock
grep -qxF 'recs codex (alt socket)' <<<"$out" && ok "recs is listed as ours on alt" || bad "recs: $out"
grep -q '^rs-recs' <<<"$out" && bad "an rs- session with our records got a hand-started line: $out" || ok "no hand-started line for rs-recs"
REMOTE_SESSION_TMUX_SOCKET=alt stopped recs

echo "== 6: a hand-started session names nothing the callers act on: stop still says it isn't running"
REMOTE_SESSION_TMUX_SOCKET=chosen rs stop ch
[ "$rc" = 0 ] && grep -q 'was not running' <<<"$out" && tmux -u -L chosen has-session -t '=ch' 2>/dev/null && ok "stop leaves ch running" || bad "stop ch: $rc: $out"
rs_summary
