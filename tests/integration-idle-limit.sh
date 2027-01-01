#!/usr/bin/env bash
# integration-idle-limit.sh: `remote-session idle` says limit, exit 7, for a session stopped at
# its usage limit, and nothing else does. A fake claude draws a screen in a throwaway tmux server (TMUX_TMPDIR,
# its own HOME) and a fake ssh runs the host-side script here, so no real host, session or network is touched.
# Runs offline. Usage: tests/integration-idle-limit.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# shellcheck disable=SC1091  # sourced at run time, like lib/common.sh
. "$(dirname "$0")/lib/status-state.sh"   # rs_status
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

# The wait at a usage limit, drawn below the prompt box where the footer is. No real capture of one exists: the wording is the
# documented one (https://code.claude.com/docs/en/interactive-mode, "Wait for a usage limit to reset")
rs_claude_copy cat "$t/keyer/claude"
rs_fake_claude "$t/bin/claude-keys" <<EOF
#!/bin/bash
cat "\$1"; stty raw -echo; exec "$t/keyer/claude" > "\$1.keys"
EOF
chmod +x "$t/bin/claude-keys"
resets='Usage limit reached · limit resets 3:45pm'
auto='Continuing automatically at 3:45pm · esc to cancel'
# waiting <name> <event> <line above the box> <box text> <line below the box>...: a session whose keys are recorded in <name>.screen.keys
waiting() {
  local name=$1 ev=$2 above=$3 box=$4; shift 4
  tmux kill-session -t "rs-$name" 2>/dev/null
  { printf '❯ do the thing\n\n%s\n\n%s\n❯ %s\n%s\n' "$above" "$border" "$box" "$border"; printf '  %s\n' "$@"; } > "$t/$name.screen"
  echo "$(( $(date +%s) - 60 )) $ev" > "$HOME/.local/state/remote-session/$name.events"
  tmux new-session -d -s "rs-$name" -x 200 -y 50 "$t/bin/claude-keys $t/$name.screen"
  rs_wait_pane "=rs-$name:" 'do the thing' 4
  for _ in $(seq 1 40); do [ -e "$t/$name.screen.keys" ] && break; sleep 0.1; done   # poll
}
is_limit() { idle "$1"; if [ "$rc" = 7 ] && [ "$out" = limit ]; then ok "$2: limit, 7"; else bad "$2: exit $rc: $out"; fi; }
is_idle() { idle "$1"; if [ "$rc" = 0 ] && [ "$out" = idle ]; then ok "$2: idle"; else bad "$2: exit $rc: $out"; fi; }

echo "== the wait below the box: limit, whatever the last event"
n=0
for ev in UserPromptSubmit PostToolUse Stop Permission; do
  n=$((n + 1)); waiting "wait$n" "$ev" "⏺ Working" "" "$resets" "$auto"; is_limit "wait$n" "after $ev"
done
waiting short Stop "⏺ Working" "" "$resets" "Continuing shortly · esc to cancel"; is_limit short "continuing shortly"
waiting reset Stop "⏺ Working" "" "Your usage limit has reset" "$auto"; is_limit reset "the limit has reset"
waiting mode Stop "⏺ Working" "" "$resets" "$auto" "⏵⏵ auto mode on (shift+tab to cycle)"; is_limit mode "a mode line under the wait"
waiting older Stop "Weekly limit reached · continuing on Sonnet" "" "$resets" "$auto"; is_limit older "an older line above the box"
waiting credits Stop "⏺ Working" "" "$resets · /usage-credits to continue now" "$auto · /usage-credits to continue now"
is_limit credits "more text after the words"
waiting other Stop "⏺ Working" "" "$resets" "$auto" "Now using usage credits for Opus"; is_limit other "an unrelated line under the wait"

echo "== at the wait, no key is pressed for approve, deny or send over a draft"
draft='1. Yes, and add tests'
for verb in approve deny send; do
  waiting "d$verb" Permission "⏺ Working" "$draft" "$resets" "$auto"
  case $verb in send) out=$(echo hello | "$here/remote-session" send "d$verb" - 2>&1); rc=$?; want=5 ;;
    *) out=$("$here/remote-session" "$verb" "d$verb" 2>&1); rc=$?; want=5 ;; esac
  sleep 0.5   # hold: a key that should not be sent must have time to arrive; there is no state to poll for
  if [ "$rc" = "$want" ]; then ok "$verb refuses, exit $want"; else bad "$verb: exit $rc: $out"; fi
  if [ ! -s "$t/d$verb.screen.keys" ]; then ok "$verb pressed no key"; else bad "$verb sent: $(od -c < "$t/d$verb.screen.keys" | head -3)"; fi
  if tmux capture-pane -p -t "=rs-d$verb:" | grep -qF "❯ $draft"; then ok "$verb left the draft"; else bad "$verb: the draft is gone"; fi
done

waiting dplain Stop "⏺ Working" "keep this" "$resets" "$auto"
out=$(echo hello | "$here/remote-session" send dplain - 2>&1); rc=$?
if [ "$rc" = 5 ] && [ ! -s "$t/dplain.screen.keys" ]; then ok "send refuses a plain draft, exit 5, no key"; else bad "send over a plain draft: exit $rc: $out"; fi

echo "== at the wait, send goes into an empty box: text and Enter, no Escape"
waiting dempty Stop "⏺ Working" "" "$resets" "$auto"
keys=$t/dempty.screen.keys
# the prompt event Claude's hook logs once the Enter has reached it
{ for _ in $(seq 1 100); do grep -q $'\r' "$keys" 2>/dev/null && break; sleep 0.1; done   # poll
  grep -q $'\r' "$keys" && echo "$(date +%s) UserPromptSubmit" >> "$HOME/.local/state/remote-session/dempty.events"; } &
out=$(echo hello | "$here/remote-session" send dempty - 2>&1); rc=$?
wait $!
if [ "$rc" = 0 ]; then ok "send is taken, exit 0"; else bad "send into an empty box: exit $rc: $out"; fi
if [ "$(od -An -c < "$keys" | tr -d ' \n')" = 'hello\r' ]; then ok "the message and one Enter, no Escape"; else bad "send sent: $(od -c < "$keys" | head -3)"; fi

echo "== the status file says permission: still no key, also with an interrupt hint under the wait"
n=0
for hint in "" "esc to interrupt"; do
  for verb in approve deny; do
    n=$((n + 1)); name=s$n
    waiting "$name" Permission "⏺ Working" "$draft" "$resets" "$auto" ${hint:+"$hint"}
    pid=$(tmux display -p -t "=rs-$name:" '#{pane_pid}')
    rs_status "$HOME/.local/state/remote-session/$name.status" permission pid="$pid" written="$(date +%s)" prompts=0
    out=$("$here/remote-session" "$verb" "$name" 2>&1); rc=$?
    sleep 0.5   # hold: a key that should not be sent must have time to arrive; there is no state to poll for
    if [ "$rc" = 5 ] && [[ $out == *"not at a permission prompt"* ]] && [ ! -s "$t/$name.screen.keys" ]; then ok "$verb refuses, no key (${hint:-no hint})"
    else bad "$verb (${hint:-no hint}): exit $rc: $out; keys $(od -c < "$t/$name.screen.keys" | head -3)"; fi
  done
done

waiting hint Stop "⏺ Working" "" "$resets" "$auto" "esc to interrupt"; is_limit hint "an interrupt hint under the wait"

echo "== a real prompt under an older box, quoting the wait: send refuses, approve presses Enter"
tmux kill-session -t rs-old 2>/dev/null
printf '%s\n❯ an old message\n%s\n Bash command\n echo "your usage limit has reset"\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel · Tab to amend\n' \
  "$border" "$border" > "$t/old.screen"
echo "$(( $(date +%s) - 60 )) Permission" > "$HOME/.local/state/remote-session/old.events"
tmux new-session -d -s rs-old -x 200 -y 50 "$t/bin/claude-keys $t/old.screen"
rs_wait_pane "=rs-old:" 'an old message' 4
out=$(echo hello | "$here/remote-session" send old - 2>&1); rc=$?
if [ "$rc" = 5 ] && [[ $out == *"permission prompt"* ]] && [ ! -s "$t/old.screen.keys" ]; then ok "send refuses over the prompt, no key"; else bad "send: exit $rc: $out"; fi
out=$("$here/remote-session" approve old 2>&1); rc=$?
if [ "$(od -An -c < "$t/old.screen.keys" | tr -d ' ')" = '\r' ]; then ok "approve pressed Enter"; else bad "approve: exit $rc: $out"; fi

echo "== a real prompt that quotes the wait is still a permission prompt"
tmux kill-session -t rs-asks 2>/dev/null
printf '❯ do the thing\n\n%s\n Bash command\n echo "%s"\n echo "%s"\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel · Tab to amend\n%s\n' \
  "$border" "$resets" "$auto" "$border" > "$t/asks.screen"
echo "$(( $(date +%s) - 60 )) Permission" > "$HOME/.local/state/remote-session/asks.events"
tmux new-session -d -s rs-asks -x 200 -y 50 "$t/bin/claude $t/asks.screen"
rs_wait_pane "=rs-asks:" 'do the thing' 4
idle asks; if [ "$rc" = 2 ] && [ "$out" = permission ]; then ok "permission, 2"; else bad "exit $rc: $out"; fi

echo "== each model's and spend limit's stop line: limit"
n=0
for what in "session limit" "weekly limit" "Opus limit" "Sonnet limit" "monthly spend limit" "individual spend limit" \
    "org's monthly spend limit" "channel's monthly spend limit" "individual usage limit" \
    "org’s monthly spend limit" "channel’s monthly spend limit"; do
  n=$((n + 1)); show "hit$n" PostToolUse "  ⎿  You've hit your $what · resets 3pm"; is_limit "hit$n" "$what"
done
show budget PostToolUse "  ⎿  You've hit your team's shared budget"; is_limit budget "team's shared budget"
show budget2 PostToolUse "  ⎿  You've hit your team’s shared budget"; is_limit budget2 "a curly apostrophe"
show goes Stop "You've hit your Opus limit · continuing on Sonnet"; is_idle goes "continuing on another model"

echo "== wrapping up: still working, not a limit"
show wrap Stop "Usage limit reached · wrapping up · limit resets 3:45pm"; is_idle wrap "above the box"
waiting wrapb Stop "⏺ Working" "" "Usage limit reached · wrapping up · limit resets 3:45pm"; is_idle wrapb "below the box"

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
