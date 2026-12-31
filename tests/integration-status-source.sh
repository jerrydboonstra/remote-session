#!/usr/bin/env bash
# integration-status-source.sh: `idle` reads the status file a session's mod writes, `idle --why` names where the word came
# from, and REMOTE_SESSION_STATE_SOURCE=screen on the host takes the file out of the read. A fake claude draws a finished
# turn in a throwaway tmux server (TMUX_TMPDIR, its own HOME), the status file beside its events says busy, and a fake ssh
# runs the host-side script here, so no real host, session or network is touched.
# Runs offline. Usage: tests/integration-status-source.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib/status-state.sh"
rs_tmpdir tmux
unset TMUX; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
rs_fake_ssh
rs_claude_copy sleep "$t/sleeper/claude"
rs_fake_claude "$t/bin/claude" <<EOS
#!/bin/bash
cat "\$1"; exec "$t/sleeper/claude" 600
EOS
S=$HOME/.local/state/remote-session
B=$(printf '─%.0s' $(seq 1 60))
printf '❯ do the thing\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n  ? for shortcuts\n' "$B" "$B" > "$t/done.screen"
tmux new-session -d -s rs-src -x 200 -y 50 "$t/bin/claude $t/done.screen"
rs_wait_pane "=rs-src:" 'do the thing' 4
[ "$(tmux display -p -t rs-src '#{pane_current_command}')" = claude ] || { echo "the fake claude doesn't show as claude here"; exit 2; }
pid=$(tmux display -p -t rs-src '#{pane_pid}')
now=$(date +%s)
printf '%s SessionStart\n%s UserPromptSubmit\n' $((now - 40)) $((now - 30)) > "$S/src.events"
rs_status "$S/src.status" busy pid="$pid" written=$((now - 2))
idle() { out=$("$ROOT/bin/remote-session" idle "$@" 2>"$t/err"); rc=$?; }
line() { sed -n "$1p" <<<"$out"; }

echo "== the status file's word, over the screen's"
idle src; [ "$rc" = 1 ] && [ "$out" = busy ] && ok "idle: busy, 1, one line" || bad "idle: exit $rc: $out $(cat "$t/err")"
echo "== --why prints the source and the file's age on a second line"
idle src --why
[ "$rc" = 1 ] && [ "$(line 1)" = busy ] && ok "the word first, with its own exit code" || bad "idle --why: exit $rc: $out $(cat "$t/err")"
[[ $(line 2) =~ ^source:\ status,\ status\ file\ age\ [0-9]+s$ ]] && ok "$(line 2)" || bad "second line: '$(line 2)'"
echo "== REMOTE_SESSION_STATE_SOURCE=screen: the screen's word"
export REMOTE_SESSION_STATE_SOURCE=screen
# the switch reads the caller's variable here only because the fake ssh keeps the environment; on a real host it is the host's
tmux set-environment -g REMOTE_SESSION_STATE_SOURCE screen
idle src; [ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle: idle, 0" || bad "screen: exit $rc: $out $(cat "$t/err")"
now=$(date +%s); printf '%s SessionStart\n%s Stop\n' $((now - 40)) $((now - 30)) > "$S/src.events"
idle src --why
[ "$rc" = 0 ] && [ "$(line 1)" = idle ] && [ "$(line 2)" = "source: events, status file off" ] && ok "$(line 2)" || bad "screen --why: exit $rc: $out $(cat "$t/err")"
unset REMOTE_SESSION_STATE_SOURCE; tmux set-environment -gu REMOTE_SESSION_STATE_SOURCE
echo "== --why with no status file, and a missing session"
rm -f "$S/src.status"; idle src --why
[ "$rc" = 0 ] && [ "$(line 2)" = "source: events, no status file" ] && ok "$(line 2)" || bad "no file: exit $rc: $out"
idle nosuch --why; [ "$rc" = 4 ] && [ "$(line 1)" = missing ] && [[ $(line 2) == "source: screen, "* ]] && ok "missing, 4: $(line 2)" || bad "missing: exit $rc: $out"
echo "== a question waits (AskUserQuestion, its dialog up): idle says question, exit 9; --why, state's note and reply follow"
cp "$ROOT/tests/fixtures-dialog/askuserquestion.screen" "$t/ask.screen"
tmux new-session -d -s rs-q -x 200 -y 50 "$t/bin/claude $t/ask.screen"
rs_wait_pane "=rs-q:" 'Which colour' 4
qpid=$(tmux display -p -t rs-q '#{pane_pid}'); now=$(date +%s)
printf '%s SessionStart\n%s UserPromptSubmit\n%s PreToolUse\n' $((now - 40)) $((now - 30)) $((now - 20)) > "$S/q.events"
rs_status "$S/q.status" busy pid="$qpid" written=$((now - 2)) tool=AskUserQuestion open_tools=1
idle q; if [ "$rc" = 9 ] && [ "$out" = question ]; then ok "idle: question, 9"; else bad "question: exit $rc: $out $(cat "$t/err")"; fi
idle q --why
if [ "$rc" = 9 ] && [ "$(line 1)" = question ] && [[ $(line 2) =~ ^source:\ status,\ status\ file\ age\ [0-9]+s$ ]]; then ok "--why: the word, then $(line 2)"; else bad "question --why: exit $rc: $out"; fi
out=$("$ROOT/bin/remote-session" reply q 2>"$t/err"); rc=$?
if [ "$rc" = 9 ] && [ -z "$out" ] && grep -qx question "$t/err"; then ok "reply: nothing on stdout, question on stderr, 9"; else bad "reply: exit $rc: out='$out' err='$(cat "$t/err")'"; fi
out=$("$ROOT/bin/remote-session" send q hello-q 2>"$t/err"); rc=$?
if [ "$rc" = 9 ] && ! tmux capture-pane -p -t =rs-q: | grep -q hello-q; then ok "send into the waiting question: exit 9, nothing typed"; else bad "send into the question: exit $rc: $out $(cat "$t/err")"; fi
rs_status "$S/q.status" busy pid="$qpid" written=$((now - 2)) tool=Bash open_tools=1
idle q; if [ "$rc" = 1 ] && [ "$out" = busy ]; then ok "another tool open: busy, 1, as today"; else bad "another tool: exit $rc: $out"; fi
tmux kill-session -t =rs-q

echo "== approve and deny refuse a question whose first option reads 1. Yes (keys recorded: an exit code alone doesn't show them)"
# a tmux that logs every send-keys before it runs the real one
realtmux=$(command -v tmux)
printf '#!/bin/bash\ncase " $* " in *" send-keys "*) echo "$*" >> "%s/keys";; esac\nexec "%s" "$@"\n' "$t" "$realtmux" > "$t/bin/tmux"; chmod +x "$t/bin/tmux"
sed 's/1\. Red/1. Yes/' "$ROOT/tests/fixtures-dialog/askuserquestion.screen" > "$t/askyes.screen"
# qcase <label> <approve|deny> <events: "<age>:<Event>,..."> <status file: busy|nofile> <written age> [expect]: no key, exit 5, the question named
qcase() {
  local label=$1 verb=$2 ev=$3 sf=$4 wr=$5 ex=${6:-} p now2 apid
  # a fresh pane each time: a key sent to the fake claude scrolls its dialog off the screen
  tmux kill-session -t =rs-a 2>/dev/null; tmux new-session -d -s rs-a -x 200 -y 50 "$t/bin/claude $t/askyes.screen"
  rs_wait_pane "=rs-a:" 'Which colour' 4; apid=$(tmux display -p -t rs-a '#{pane_pid}')
  now2=$(date +%s); : > "$S/a.events"
  for p in ${ev//,/ }; do echo "$((now2 - ${p%%:*})) ${p#*:}" >> "$S/a.events"; done
  if [ "$sf" = nofile ]; then rm -f "$S/a.status"; else rs_status "$S/a.status" busy pid="$apid" written=$((now2 - wr)) tool=AskUserQuestion open_tools=1; fi
  rm -f "$t/keys"
  out=$("$ROOT/bin/remote-session" "$verb" a ${ex:+--expect "$ex"} 2>"$t/err"); rc=$?
  if [ "$rc" = 5 ] && [ ! -e "$t/keys" ] && grep -qi 'question' "$t/err"; then ok "$label: $verb sends no key, exit 5, names the question"
  else bad "$label: $verb exit $rc, keys [$(cat "$t/keys" 2>/dev/null)]: $out $(cat "$t/err")"; fi
}
QJ="40:SessionStart,30:UserPromptSubmit,20:PreToolUse"
qcase "Permission line in the file's own second" approve "$QJ,0:Permission" busy 0
qcase "Permission line a second newer than the file" deny "$QJ,0:Permission" busy 1
qcase "the file is the newer one" approve "$QJ,3:Permission" busy 0
qcase "the file is the newer one" deny "$QJ,3:Permission" busy 0
qcase "--expect with the question's own words" approve "$QJ,0:Permission" busy 0 "Which colour do you prefer?"
qcase "no usable status file, Permission last, the screen shows a question" approve "$QJ,0:Permission" nofile 0
qcase "no usable status file, Permission last, the screen shows a question" deny "$QJ,0:Permission" nofile 0
tmux kill-session -t =rs-a
echo "== a real permission prompt over a waiting question still gets its key (guard)"
cp "$ROOT/tests/fixtures-dialog/permission.screen" "$t/perm.screen"
tmux new-session -d -s rs-p -x 200 -y 50 "$t/bin/claude $t/perm.screen"
rs_wait_pane "=rs-p:" 'Bash command' 4
ppid=$(tmux display -p -t rs-p '#{pane_pid}'); now=$(date +%s)
printf '%s SessionStart\n%s UserPromptSubmit\n%s PreToolUse\n%s Permission\n' $((now - 40)) $((now - 30)) $((now - 20)) "$now" > "$S/p.events"
rs_status "$S/p.status" permission pid="$ppid" written="$now" tool=AskUserQuestion open_tools=2 permission_source=screen
rm -f "$t/keys"; "$ROOT/bin/remote-session" approve p >/dev/null 2>&1
if grep -q 'Enter' "$t/keys" 2>/dev/null; then ok "approve: Enter sent"; else bad "approve sent [$(cat "$t/keys" 2>/dev/null)]"; fi
rm -f "$t/keys"; "$ROOT/bin/remote-session" deny p >/dev/null 2>&1
if grep -q 'Escape' "$t/keys" 2>/dev/null; then ok "deny: Escape sent"; else bad "deny sent [$(cat "$t/keys" 2>/dev/null)]"; fi
tmux kill-session -t =rs-p

echo "== usage"
for a in "src --how" "src --why --why" "--why"; do
  idle $a; [ "$rc" = 64 ] && ok "idle $a is a usage error" || bad "idle $a: exit $rc: $out"
done
echo "== stop removes the status files"
rs_status "$S/src.status" idle pid="$pid"; : > "$S/src.status.tmp"
tmux kill-session -t =rs-src
"$ROOT/bin/remote-session" stop src >/dev/null 2>&1
[ ! -e "$S/src.status" ] && [ ! -e "$S/src.status.tmp" ] && ok "both are gone" || bad "left: $(ls "$S" | tr '\n' ' ')"
rs_summary
