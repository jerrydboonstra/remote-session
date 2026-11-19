#!/usr/bin/env bash
# integration-mode-check.sh: the mode check `remote-session start --mode M` runs once claude is at its prompt reads the status line, not the
# last line of the pane, and stops a session only on a status line that was found, shows another mode, and belongs to a session
# that has started no turn (a prompt or tool event in the events file, or "esc to interrupt" on the screen). The status line is
# the first line under the prompt line (❯) shaped like one, a ⏸ or ⏵⏵ glyph and a mode, so a pane whose last line is transcript
# text, an incoming "Message from" line, a rule or a sentence that mentions a mode passes; a pane with no status line warns and
# leaves the session running; a wrong mode on a session that has started a turn warns and leaves it running; a wrong mode on an
# idle session is still stopped. A fake claude draws the screen named in $t/scenario, in a throwaway tmux server (TMUX_TMPDIR,
# its own HOME), so no real host or session is touched.
# Runs offline. Usage: tests/integration-mode-check.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a fake claude: logs the SessionStart event the hooks would (after a UserPromptSubmit for the scenario "turn-wrong"), then
# draws the screen named in $t/scenario: some transcript, the prompt box between two borders, and a status line
bar=$(printf '─%.0s' $(seq 1 40))
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; esac
sc=\$(cat "$t/scenario")
case "\$sc" in turn-wrong|turn-transcript) echo "\$(date +%s) UserPromptSubmit" >> "\$RS_EVENTS" ;; pretool-wrong) echo "\$(date +%s) PreToolUse" >> "\$RS_EVENTS" ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
echo "● Round 2's points are fixed. 1: the merge keeps both sides."
case "\$sc" in
  transcript-last) printf '%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n\nRound 2 is fixed: 1. the merge keeps both sid\n' "$bar" "$bar" ;;
  message-last)    printf '%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n\n› Message from @session-b: From host:session-a ...\n' "$bar" "$bar" ;;
  quoted-below)    printf '%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n\nNote: I switched to plan mode on your request.\n' "$bar" "$bar" ;;
  busy-box)        printf '✻ Thinking… (3s · esc to interrupt)\n%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n' "$bar" "$bar" ;;
  no-status)       printf '%s\n❯ \n%s\n\nRound 2 is fixed: 1. the merge keeps both sid\n' "$bar" "$bar" ;;
  turn-transcript) printf '✻ Thinking… (3s · esc to interrupt)\n%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n\nRound 2 is fixed: 1. the merge keeps both sid\n' "$bar" "$bar" ;;
  above-status)    printf '  ⏸ manual mode on (an earlier screen, in the transcript)\n%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n' "$bar" "$bar" ;;
  rule-below)      printf '%s\n❯ \n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n%s\nDefault is plan mode on here.\n' "$bar" "$bar" "$bar" ;;
  noborder-quoted) printf '❯ \n\nNote: I switched to plan mode on your request.\n' ;;
  busy-wrong)      printf '✻ Thinking… (3s · esc to interrupt)\n%s\n❯ \n%s\n  ⏸ manual mode on (shift+tab to cycle)\n' "$bar" "$bar" ;;
  idle-wrong|turn-wrong|pretool-wrong) printf '%s\n❯ \n%s\n  ⏸ manual mode on (shift+tab to cycle)\n' "$bar" "$bar" ;;
esac
exec sleep 600
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# alive <name>: the tool lists the session (the fake is a sleep, so its state reads exited; what matters is that tmux still has it)
alive() { "$here/remote-session" list 2>/dev/null | grep -q "^$1 "; }

for sc in transcript-last message-last quoted-below rule-below above-status busy-box turn-transcript; do
  echo "== $sc: the status line is found, whatever the last line of the pane is"
  echo "$sc" > "$t/scenario"
  rs start "m-$sc" run --mode auto
  [ "$rc" = 0 ] && alive "m-$sc" && grep -q 'auto mode on' <<<"$out" && ! grep -q 'stopped it' <<<"$out" \
    && ok "--mode auto with a prompt: started and still running, the check read the status line" || bad "$sc: exit $rc, alive=$(alive "m-$sc" && echo yes || echo no): $out"
  rs stop "m-$sc" >/dev/null
done

echo "== no status line on the screen, even with text that mentions a mode: a warning, and the session is left running"
for sc in no-status noborder-quoted; do
  echo "$sc" > "$t/scenario"
  rs start "m-$sc" run --mode auto
  [ "$rc" = 0 ] && alive "m-$sc" && grep -q 'no status line on the screen' <<<"$out" && grep -q 'mode not read' <<<"$out" && ! grep -q 'stopped it' <<<"$out" \
    && ok "$sc: started, warned that the mode wasn't checked, still running" || bad "$sc: exit $rc, alive=$(alive "m-$sc" && echo yes || echo no): $out"
  rs stop "m-$sc" >/dev/null
done

echo "== a found status line with another mode"
echo idle-wrong > "$t/scenario"
rs start m-idle run --mode auto
[ "$rc" = 5 ] && ! alive m-idle && grep -q "asked for --mode auto, but the session shows '⏸ manual mode on'" <<<"$out" \
  && ok "an idle session in the wrong mode is stopped, as before (exit 5)" || bad "wrong mode, idle: exit $rc, alive=$(alive m-idle && echo yes || echo no): $out"
for sc in turn-wrong pretool-wrong busy-wrong; do
  echo "$sc" > "$t/scenario"
  rs start "m-$sc" run --mode auto
  [ "$rc" = 0 ] && alive "m-$sc" && grep -q 'has started a turn, so it is left running' <<<"$out" && ! grep -q 'stopped it' <<<"$out" \
    && ok "$sc: a session that has started a turn is not stopped for it: a warning, still running" || bad "$sc: exit $rc, alive=$(alive "m-$sc" && echo yes || echo no): $out"
  rs stop "m-$sc" >/dev/null
done

rs_summary
