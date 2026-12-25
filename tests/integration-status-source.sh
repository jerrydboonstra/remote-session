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
