#!/usr/bin/env bash
# integration-idle-limit.sh: `remote-session idle` says limit, exit 7, for a session stopped at
# its usage limit, and nothing else does. A fake claude draws a screen in a throwaway tmux server (TMUX_TMPDIR,
# its own HOME) and a fake ssh runs the host-side script here, so no real host, session or network is touched.
# Runs offline. Usage: tests/integration-idle-limit.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"

# a fake ssh: runs its last argument (the "bash -s -- ..." line) here, with the script on stdin
rs_fake_ssh
# a fake claude: draws the screen it is given and waits, as claude does between turns; it waits in a copy of
# sleep named claude, since tmux names the pane's command from the program running, not a script's name (see rs_claude_copy)
rs_claude_copy sleep "$t/sleeper/claude"
rs_fake_claude "$t/bin/claude" <<EOF
#!/bin/bash
cat "\$1"; exec "$t/sleeper/claude" 600
EOF
chmod +x "$t/bin/ssh" "$t/bin/claude"

border=$(printf '─%.0s' $(seq 1 60))
# show <name> <event> <line above the prompt box> [status line]: a session whose hook log ends in <event>
show() {
  tmux kill-session -t "rs-$1" 2>/dev/null
  printf '> do the thing\n\n%s\n\n%s\n> \n%s\n  %s\n' "$3" "$border" "$border" "${4:-? for shortcuts}" > "$t/$1.screen"
  echo "$(( $(date +%s) - 60 )) $2" > "$HOME/.local/state/remote-session/$1.events"
  tmux new-session -d -s "rs-$1" -x 200 -y 50 "$t/bin/claude $t/$1.screen"
  rs_wait_pane "=rs-$1:" 'do the thing' 4
}
idle() { out=$("$here/remote-session" idle "$1" 2>&1); rc=$?; }

echo "== a turn cut off by a usage limit: limit, exit 7"
show lim UserPromptSubmit "  ⎿  Claude usage limit reached. Your limit will reset at 5pm (Europe/London)."
[ "$(tmux display -p -t rs-lim '#{pane_current_command}')" = claude ] || { echo "the fake claude doesn't show as claude here"; exit 2; }
idle lim; [ "$rc" = 7 ] && [ "$out" = limit ] && ok "limit, 7" || bad "exit $rc: $out"
show lim2 PostToolUse "  ⎿  5-hour limit reached · resets 3pm"
idle lim2; [ "$rc" = 7 ] && [ "$out" = limit ] && ok "the newer wording, after a tool: limit, 7" || bad "exit $rc: $out"
show lim3 Stop "You've hit your limit · resets 3pm (America/New_York)"
idle lim3; [ "$rc" = 7 ] && [ "$out" = limit ] && ok "even when a Stop came first: limit, 7" || bad "exit $rc: $out"

show lim4 PostToolUse "  ⎿  Usage limit reached · limit resets 5pm"
idle lim4; [ "$rc" = 7 ] && [ "$out" = limit ] && ok "Claude Code 2.1's wording: limit, 7" || bad "exit $rc: $out"
show lim5 PostToolUse "Usage limit reached · continuing automatically at 5pm · esc to cancel"
idle lim5; [ "$rc" = 7 ] && [ "$out" = limit ] && ok "waiting to continue on its own: limit, 7" || bad "exit $rc: $out"

echo "== not a limit"
# notices Claude draws while it keeps working, each naming a limit and its reset (seen as false limits in live runs).
# The last two also hold a stop wording, so only the exclusion reads them as idle
n=0
for line in "You've used 91% of your weekly limit · limit resets Oct 14" "Approaching usage limit · resets 5pm" \
    "Now using usage credits for Opus · Your Opus limit resets 3pm" "Lower-priority mode is back on until your limit resets at 5pm" \
    "Fable limit reached · continuing on Opus" "Fast limit reached and temporarily disabled · resets in 8m" \
    "Weekly limit reached · continuing on Sonnet" "Usage limit reached · now using usage credits"; do
  n=$((n + 1)); show "warn$n" Stop "$line"
  idle "warn$n"; [ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle under \"$line\"" || bad "\"$line\": exit $rc: $out"
done
show done Stop "✻ Worked for 2s · done 10:10 PM"
idle done; [ "$rc" = 0 ] && [ "$out" = idle ] && ok "a finished turn is idle" || bad "exit $rc: $out"
show quote UserPromptSubmit "The 5-hour limit resets at 3pm, so wait for it." "esc to interrupt"
idle quote; [ "$rc" = 1 ] && [ "$out" = busy ] && ok "a running turn quoting the notice is busy" || bad "exit $rc: $out"
show later UserPromptSubmit "  ⎿  Claude usage limit reached. Your limit will reset at 5pm.
> carry on

  Working on it" "esc to interrupt"
idle later; [ "$rc" = 1 ] && [ "$out" = busy ] && ok "a new turn after the limit reset is busy" || bad "exit $rc: $out"
idle nosuch; [ "$rc" = 4 ] && [ "$out" = missing ] && ok "a missing session is still missing, 4" || bad "exit $rc: $out"

rs_summary
