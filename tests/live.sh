#!/usr/bin/env bash
# Live test against the configured host, on Haiku: a few cents a run.
# Covers start, send (a lost Enter, queued while busy, around a /compact), idle (busy, idle, permission, exited, missing), screen, stop, list,
# the refusals, and preflight's three catches. Host local runs it on this machine. Its sessions run on a tmux server of
# their own. A REMOTE_SESSION_TMUX_SOCKET in the environment (a caller's session's) makes it refuse, exit 2, unless RS_LIVE_ALLOW_SOCKET=1 says to use that server on purpose;
# RS_LIVE_DEFAULT_SERVER=1 asks for the default server.
# Wake cases (and typed_case, which adds the checks for text starting with / or @) use wake_case <label> <setup fn> <want exit> <text in send's output> <delivered 0|1> <message> [busy 0|1] (defined below);
# <text> may list words split by | (any one will do); a setup is a plain function that puts the session in a state, so a new case is one call.
# Usage: tests/live.sh
set -uo pipefail
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
# start has no default model, so this test names its cheap one (a session on the host's default could cost more)
export REMOTE_SESSION_MODEL=${REMOTE_SESSION_MODEL:-haiku}
HOST=${REMOTE_SESSION_HOST:-$(cat "${XDG_CONFIG_HOME:-$HOME/.config}/remote-session/host" 2>/dev/null)}
[ -n "$HOST" ] || { echo "no host: set REMOTE_SESSION_HOST or ~/.config/remote-session/host"; exit 2; }
# a caller's socket is a server with other sessions on it (a caller's); this run starts, stops and signals sessions, so it asks first
if [ -n "${REMOTE_SESSION_TMUX_SOCKET:-}" ] && [ "${RS_LIVE_DEFAULT_SERVER:-}" != 1 ] && [ "${RS_LIVE_ALLOW_SOCKET:-}" != 1 ]; then
  echo "REMOTE_SESSION_TMUX_SOCKET=$REMOTE_SESSION_TMUX_SOCKET is set: this run would put its sessions on that server. Unset it to run on a server of its own, or set RS_LIVE_ALLOW_SOCKET=1 to use it on purpose"; exit 2
fi
N=rs-live-$$ pass=0 fail=0
# on_host <command>: run a shell command where the sessions run: over ssh, or here for host local. R is the folder
# starts run in there, unexpanded so the host's own $HOME applies over ssh
if [ "$HOST" = local ]; then on_host() { bash -c "$1"; }; R=${REMOTE_SESSION_RUNS:-$HOME/runs}
else on_host() { ssh -o BatchMode=yes "$HOST" "$1"; }; R='$HOME/runs'; fi
# the run's sessions go on a tmux server of its own, so nothing it does reaches the host's default server or a caller's;
# the trap ends that server only when this run made it. RS_LIVE_DEFAULT_SERVER=1 runs on the default server instead,
# to check that path (it ends nothing there but its own session)
own_sock=""
if [ "${RS_LIVE_DEFAULT_SERVER:-}" = 1 ]; then unset REMOTE_SESSION_TMUX_SOCKET
elif [ -z "${REMOTE_SESSION_TMUX_SOCKET:-}" ]; then own_sock=$N; export REMOTE_SESSION_TMUX_SOCKET=$N; fi
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
# every failure shows the session's screen and last events, so one run is enough to see why
bad() { fail=$((fail + 1)); echo "  FAIL  $*"
  "$RS" screen "$N" --lines 40 2>/dev/null | sed 's/^/    screen | /'
  on_host "tail -5 ~/.local/state/remote-session/$N.events 2>/dev/null" | sed 's/^/    events | /'; }
# the screens and timings this test expects are Claude Code's; say which one ran, here and where the sessions run
echo "claude here: $(claude --version 2>&1 | head -1)"
[ "$HOST" = local ] || echo "claude on $HOST: $(on_host 'claude --version' 2>&1 | head -1)"
# --- the wake-case harness. A case puts the session into a named state (a setup function), sends through
# remote-session send, and checks three things: what send printed, whether the text reached the session's turn
# (prompt events in the hook log: exactly one, or none when send refused), and the prompt box afterwards.
# Not delivered rests on send's exit code and words: keystrokes into a dialog fire no prompt event, so the count alone can't show it.
# wake_case <label> <setup> <exit> <text in send's output> <delivered: 0|1> <message> [busy]
# busy=1 skips settle: a screen with a running turn never holds still (the spinner's timer changes), so settle would burn its full 8 s
keys() { on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} send-keys -t \"=rs-$N:\" $*"; }
prompts() { local n; n=$(on_host "grep -c ' UserPromptSubmit\$' ~/.local/state/remote-session/$N.events 2>/dev/null" | tr -d ' \n'); echo "${n:-0}"; }
# box_text: what sits between the prompt box's last two borders
box_text() { "$RS" screen "$N" --lines 60 | LC_ALL=C awk '/^────────/ { b[++n] = NR } { l[NR] = $0 }
  END { if (n < 2) { print "(no prompt box on screen)"; exit } for (i = b[n-1] + 1; i < b[n]; i++) { s = l[i]; sub(/^([ \t]|\302\240)*(>|❯)?([ \t]|\302\240)*/, "", s); if (s != "") print s } }'; }
# settle: until two reads of the screen, a second apart, agree (a dialog takes a moment to draw)
settle() { local a b i; a=$("$RS" screen "$N" --lines 60); for i in 1 2 3 4 5 6 7 8; do sleep 1; b=$("$RS" screen "$N" --lines 60); [ "$a" = "$b" ] && return 0; a=$b; done; }
wake_case() {
  local what=$1 setup=$2 want=$3 text=$4 delivered=$5 msg=$6 busy=${7:-0} out rc before after screen0 screen1
  # a setup of "true" leaves the state the caller built (a running turn, for the busy case), so only a real setup waits first
  [ "$setup" = true ] || quiesce; $setup; [ "$busy" = 1 ] || settle
  before=$(prompts); screen0=$("$RS" screen "$N" --lines 60)
  out=$("$RS" send "$N" "$msg" 2>&1); rc=$?
  # a text of "a|b" accepts either word: a send made while /compact runs is "sent" if Claude holds it and submits it when the compaction ends, or "queued" if a tool event lands first
  local t hit=""; while IFS= read -r t; do grep -qF -- "$t" <<<"$out" && hit=1; done < <(tr '|' '\n' <<<"$text")
  if [ "$rc" = "$want" ] && [ -n "$hit" ]; then ok "$what: send said '$text'"
  else bad "$what: send exit $rc (want $want): $(tr '\n' ' ' <<<"$out" | head -c 300)"; return 1; fi
  if [ "$delivered" = 1 ]; then
    local i; for i in $(seq 1 90); do [ "$(prompts)" -gt "$before" ] && break; sleep 1; done
    wait_idle 60; sleep 2
    after=$(prompts)
    [ "$after" = $((before + 1)) ] && ok "$what: reached the turn once" || bad "$what: $((after - before)) prompt events (want 1)"
    [ -z "$(box_text)" ] && ok "$what: the prompt box is empty" || bad "$what: the box holds: $(box_text | head -c 200)"
  else
    sleep 5; after=$(prompts)
    [ "$after" = "$before" ] && ok "$what: never reached the turn" || bad "$what: $((after - before)) prompt events (want 0)"
    # the bottom bar (▔▔▔) and the effort line (◐ medium · /effor, cut short by Claude Code, which comes and goes while a draft is in the box) carry
    # Claude Code's own passing hints, and so does the focus-events note; blank lines move with them. All are left out, in every wake case (a delivered message lands in the box, which box_text checks)
    settle; screen1=$("$RS" screen "$N" --lines 60)
    [ "$(sed -e 's/[ \t]*$//' -e '/▔▔▔▔/d' -e '/◐ /d' -e '/tmux focus-events/d' -e '/^$/d' <<<"$screen1")" = "$(sed -e 's/[ \t]*$//' -e '/▔▔▔▔/d' -e '/◐ /d' -e '/tmux focus-events/d' -e '/^$/d' <<<"$screen0")" ] && ok "$what: the screen is as it was" \
      || bad "$what: the screen changed: $(diff <(sed -e 's/[ \t]*$//' -e '/▔▔▔▔/d' -e '/◐ /d' -e '/tmux focus-events/d' -e '/^$/d' <<<"$screen0") <(sed -e 's/[ \t]*$//' -e '/▔▔▔▔/d' -e '/◐ /d' -e '/tmux focus-events/d' -e '/^$/d' <<<"$screen1") | head -6 | tr '\n' '|')"
  fi
}
open_dialog() { "$RS" send "$N" /help >/dev/null 2>&1; sleep 1; }
close_dialog() { keys Escape; sleep 1; wait_idle 30; }   # idle first: a send right after Escape can find the session still busy
# busy_turn: a turn long enough to still run when the send arrives (a thousand numbers is several seconds on Haiku)
busy_turn() { "$RS" send "$N" "Write the whole numbers from 1 to 1000, one per line, and nothing else." >/dev/null 2>&1
  local i; for i in 1 2 3 4 5 6 7 8 9 10; do [ "$("$RS" idle "$N" 2>/dev/null)" = busy ] && break; sleep 1; done; sleep 1; }
# seed_turn: a compaction needs a conversation to compact (after /clear there is none)
seed_turn() { "$RS" send "$N" "Reply with the word SEED." >/dev/null 2>&1; sleep 2; wait_idle 60; sleep 1; }
# starts: how many SessionStart events the session has logged (a /compact ends with one; seen in a 2.1.303 run's log)
starts() { local n; n=$(on_host "grep -c ' SessionStart\$' ~/.local/state/remote-session/$N.events 2>/dev/null" | tr -d ' \n'); echo "${n:-0}"; }
# compact_running: /compact sent, still compacting. Its end shows as a SessionStart event.
# remote-session reads a compacting session as idle (a slash command logs no prompt event), so send pastes at once. Claude Code holds the text until the compaction ends, and send says 'queued' when it sees the SessionStart before the prompt event, 'sent' when both land inside one 0.25 s poll; the case accepts either.
# A compaction of a short conversation took 2 to 6 s after the send returned (it takes 2 s to return), so the check reads the log the moment send comes back, with no wait of its own, and a conversation of a few hundred lines gives it more to summarise. One that still ended first is tried again, three times in all, before the case fails.
compact_running() { local b n
  for n in 1 2 3; do
    "$RS" send "$N" "Write the whole numbers from 1 to 300, one per line, and nothing else." >/dev/null 2>&1; sleep 2; wait_idle 60; sleep 1
    b=$(starts); "$RS" send "$N" /compact >/dev/null 2>&1
    [ "$(starts)" = "$b" ] && return 0
    wait_idle 60; sleep 1
  done
  bad "compact_running: /compact had ended before the send, three times"; }
# compact_done: /compact finished; the SessionStart that ends it is in the log
compact_done() { local b i; seed_turn; b=$(starts); "$RS" send "$N" /compact >/dev/null 2>&1
  for i in $(seq 1 90); do [ "$(starts)" -gt "$b" ] && break; sleep 1; done
  [ "$(starts)" -gt "$b" ] || bad "compact_done: /compact never ended in 90 s"
  wait_idle 60; sleep 1; }   # the SessionStart that ends a compaction comes a moment before the state reads idle
# at_file: a file for @ to point at, in the session's folder
at_file() { on_host "echo hi > $R/rs-live-tests/two/atfile.txt" || bad "at_file: couldn't write the file"; }
# echoed <message>: the prompt line on screen shows the message as it was sent (a menu pick would have changed it)
# on_screen <lines> <grep args>: grep the screen after capturing it. A pipe from screen into grep -q under pipefail reports
# failure whenever grep quits at its match before screen has finished writing (a false FAIL, or a false ok on a negative check)
on_screen() { local n=$1 sc; shift; sc=$("$RS" screen "$N" --lines "$n" 2>/dev/null); grep "$@" <<<"$sc"; }
echoed() { wait_screen 15 60 -qF -- "❯ $1" && ok "echoed as sent: $1" || bad "not echoed as sent: $1"; }
# typed_case <wake_case args>: a wake case, then the message shows as sent, no menu or dialog is left open and nothing restarted the session
typed_case() { local s; quiesce; s=$(starts); [ "$s" -ge 1 ] || bad "$1: no SessionStart logged yet, so the restart check would prove nothing"
  wake_case "$@" || return 1; echoed "$6"
  [ "$(starts)" = "$s" ] && ok "$1: nothing else ran (no session restart)" || bad "$1: the session restarted"
  on_screen 15 -qE '[Ee]sc to (cancel|close)|for commands' && bad "$1: a menu or dialog is open" || ok "$1: no menu or dialog left open"; }
# lost_enter_case: a send whose Enter never arrives (a <name>.drop-enter file makes remote-session skip it once) says so
# and leaves its text in the box; the next send clears that text and lands once, as sent and not appended to it. An
# owner's own draft, which remote-session never pasted, is left alone.
lost_enter_case() {
  local m1="Reply with the word LOST-ENTER-1." m2="Reply with the word LOST-ENTER-2." out rc before
  on_host "touch ~/.local/state/remote-session/$N.drop-enter"; before=$(prompts)
  out=$("$RS" send "$N" "$m1" 2>&1); rc=$?
  if [ "$rc" = 5 ] && grep -qF "Enter was lost" <<<"$out"; then ok "a send whose Enter is lost says so"
  else bad "a send whose Enter is lost: exit $rc (want 5): $(tr '\n' ' ' <<<"$out" | head -c 300)"; return 1; fi
  [ "$(prompts)" = "$before" ] && ok "the lost send never reached the turn" || bad "the lost send reached the turn"
  [ "$(box_text | sed 's/[ \t]*$//')" = "$m1" ] && ok "its text is left in the box" || bad "the box holds: $(box_text | head -c 200)"
  wake_case "the next send, after a lost Enter" true 0 "cleared the text" 1 "$m2" || return 1
  on_screen 60 -qF -- "❯ $m2" && ok "the next send arrived as sent, not appended" || bad "the next send isn't on screen as sent"
  on_screen 60 -qF -- "❯ $m1" && bad "the lost text was submitted after all" || ok "the lost text was never submitted"
  # the same on a busy session: the lost Enter shows at once (a queued message leaves the box empty), a second send is
  # refused while the text sits there (it would be pasted after it and go in as one message), and once the turn has
  # ended the next send clears it and lands as sent
  local m5="Reply with the word LOST-ENTER-5." m6="Reply with the word LOST-ENTER-6." m7="Reply with the word LOST-ENTER-7."
  "$RS" send "$N" "Write the whole numbers from 1 to 4000, one per line, and nothing else." >/dev/null 2>&1
  local i; for i in 1 2 3 4 5 6 7 8 9 10; do [ "$("$RS" idle "$N" 2>/dev/null)" = busy ] && break; sleep 1; done
  [ "$("$RS" idle "$N" 2>/dev/null)" = busy ] || { bad "the long turn is not running, so a busy send cannot be tested"; return 1; }
  before=$(prompts)
  on_host "touch ~/.local/state/remote-session/$N.drop-enter"
  out=$("$RS" send "$N" "$m5" 2>&1); rc=$?
  if [ "$rc" = 5 ] && grep -qF "sent while busy, but the Enter was lost" <<<"$out"; then ok "a busy send whose Enter is lost says so"
  else bad "a busy send whose Enter is lost: exit $rc (want 5): $(tr '\n' ' ' <<<"$out" | head -c 300)"; fi
  out=$("$RS" send "$N" "$m6" 2>&1); rc=$?
  if [ "$rc" = 5 ] && grep -qF "earlier send's text is still in its prompt box" <<<"$out"; then ok "a second busy send is refused while the text sits there"
  else bad "a second busy send: exit $rc (want 5): $(tr '\n' ' ' <<<"$out" | head -c 300)"; fi
  [ "$(box_text | sed 's/[ \t]*$//')" = "$m5" ] && ok "the stranded text alone is in the box" || bad "the box holds: $(box_text | head -c 200)"
  wait_idle 300 || { bad "the long turn never ended"; return 1; }
  sleep 1
  wake_case "the next send, once the busy turn has ended" true 0 "cleared the text" 1 "$m7" || return 1
  on_screen 60 -qF -- "❯ $m7" && ok "it arrived as sent, not appended" || bad "the send isn't on screen as sent"
  on_screen 60 -qE "❯ .*($m5|$m6)" && bad "a stranded or refused text was submitted" || ok "neither the stranded nor the refused text was submitted"
  # an owner's draft: a second lost Enter leaves a record, the owner clears that text and types their own, and the next
  # send must not clear it (the record exists, but the box no longer holds the text it names)
  on_host "touch ~/.local/state/remote-session/$N.drop-enter"
  "$RS" send "$N" "Reply with the word LOST-ENTER-3." >/dev/null 2>&1
  keys C-c; sleep 1; keys -l "'owner draft in the box'"; sleep 1
  [ "$(box_text | sed 's/[ \t]*$//')" = "owner draft in the box" ] && ok "the owner's draft is in the box" || bad "the box holds: $(box_text | head -c 200)"
  out=$("$RS" send "$N" "Reply with the word LOST-ENTER-4." 2>&1); rc=$?
  if [ "$rc" = 5 ] && grep -qF "draft" <<<"$out" && ! grep -qF "cleared the text" <<<"$out"; then ok "a send to an owner's draft is refused and clears nothing"
  else bad "a send over an owner's draft: exit $rc (want 5): $(tr '\n' ' ' <<<"$out" | head -c 300)"; fi
  sleep 1; on_screen 60 -qF "owner draft in the box" && ok "an owner's draft is not cleared" || bad "an owner's draft was cleared"
  # nothing was sent, so no turn is running; clear the draft so the cases after this one start from an empty box
  keys C-c; sleep 1
  [ -z "$(box_text | tr -d '[:space:]')" ] && ok "the owner's draft is cleared by the owner" || bad "the box still holds: $(box_text | head -c 200)"
}
# expect <what> <exit code> <text in output, or ""> -- <remote-session args>
expect() {
  local what=$1 want=$2 text=$3; shift 4
  local out rc; out=$("$RS" "$@" 2>&1); rc=$?
  # a text of "a|b" accepts either word, as in wake_case
  local t hit=""; [ -n "$text" ] || hit=1; while IFS= read -r t; do [ -z "$t" ] || ! grep -qF -- "$t" <<<"$out" || hit=1; done < <(tr '|' '\n' <<<"$text")
  if [ "$rc" = "$want" ] && [ -n "$hit" ]; then ok "$what"
  else bad "$what: exit $rc (want $want): $(tr '\n' ' ' <<<"$out" | head -c 300)"; return 1; fi
}
wait_idle() {  # wait_idle <seconds>: until idle or permission
  local i; for i in $(seq 1 "$1"); do
    case $("$RS" idle "$N" 2>/dev/null) in idle|permission) return 0 ;; esac; sleep 1
  done; return 1
}
# quiesce: before a case sets up its state, wait (at most 60 s) for the turn before it to end, and clear a draft an earlier
# failed case left in the box (typed), so one failure doesn't fail the cases after it and a slow host isn't sent to while busy
quiesce() { local i; for i in $(seq 1 60); do
    case $("$RS" idle "$N" 2>/dev/null) in busy) ;; typed) keys C-u >/dev/null 2>&1 ;; *) return 0 ;; esac; sleep 1
  done; return 1; }
# wait_screen <seconds> <lines> <grep args>: poll the screen until it matches, so a slow host's late draw isn't a failure
wait_screen() { local t=$1 n=$2 i; shift 2; for i in $(seq 1 "$t"); do on_screen "$n" "$@" && return 0; sleep 1; done; return 1; }
# stop deliberately leaves <name>.events behind, so a finished run can still be read
# post-mortem. A test is the one caller that has nothing to read afterwards, so it takes
# its own file with it; without this the state dir grew by one file per run forever.
# kill-server can leave its socket file behind, so the trap removes that too (tmux's own path for a -L name, expanded
# on the host)
end_sock=""
[ -z "$own_sock" ] || end_sock="tmux -L $own_sock kill-server 2>/dev/null; rm -f \"\${TMUX_TMPDIR:-/tmp}/tmux-\$(id -u)/$own_sock\";"
trap '"$RS" stop "$N" >/dev/null 2>&1; [ -z "${TN:-}" ] || "$RS" stop "$TN" >/dev/null 2>&1; on_host "$end_sock rm -rf $R/rs-live-tests /tmp/rs-untrusted ~/.local/state/remote-session/$N.events ${TN:+~/.local/state/remote-session/$TN.events ~/.local/state/remote-session/$TN.plain} ~/.local/state/remote-session/$N.settings.json ~/.local/state/remote-session/$N.last-screen"' EXIT

echo "== start and a first reply"
expect "start sends the prompt" 0 "sent the prompt" -- start "$N" rs-live-tests/one --mode default "Reply with the single word PONG."
wait_idle 60 && ok "reaches idle" || bad "never idle"
expect "idle says idle" 0 idle -- idle "$N"
expect "screen shows the reply" 0 PONG -- screen "$N"
# the running claude's own environment: no other session's identity in it, even when the tmux server was started from
# a Claude session (a caller's server can be). Linux's ps shows it with e, macOS's with -E
case $(on_host uname) in Linux) psenv="ps eww" ;; Darwin) psenv="ps -wwE" ;; *) psenv="" ;; esac
if [ -n "$psenv" ]; then
  envs=$(on_host "p=\$(tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} display -p -t rs-$N '#{pane_pid}'); $psenv -o command= -p \$(pgrep -P \$p | head -1)")
  leak=$(grep -oE '(^| )(CLAUDECODE|CLAUDE_CODE_SESSION_ID|CLAUDE_CODE_MESSAGING_TOKEN|CLAUDE_CODE_HOST_SESSION_ID)=' <<<"$envs" | tr -d ' =' | tr '\n' ' ')
  grep -q 'RS_EVENTS=' <<<"$envs" && [ -z "$leak" ] && ok "claude carries no other session's Claude variables" \
    || bad "claude's environment: ${leak:-unreadable}"   # names only: the values can hold tokens
else echo "  skip  claude's environment: this host's ps doesn't show it"; fi

echo "== --allow grants a rule to this session only"
"$RS" stop "$N" >/dev/null
expect "start in default mode with one rule allowed" 0 "sent the prompt" -- start "$N" rs-live-tests/one --mode default --allow 'Bash(echo *)' "Use the Bash tool to run exactly: echo ALLOW-OK"
wait_idle 60 && ok "reaches idle" || bad "never idle"
expect "the allowed command ran without a prompt" 0 idle -- idle "$N"
expect "screen shows its output" 0 ALLOW-OK -- screen "$N"
expect "a rule with a quote is a usage error" 64 "takes a rule" -- start "$N-x" rs-live-tests/one --mode default --allow 'Bash(x"y)' hi

echo "== --resume starts a session on an earlier conversation, with the usual start-up"
"$RS" stop "$N" >/dev/null
expect "a conversation with a code word" 0 "sent the prompt" -- start "$N" rs-live-tests/one --mode default "The code word is MAUVE-7. Reply with the single word OK."
wait_idle 60 && ok "reaches idle" || bad "never idle"
# the conversation's id is its transcript's name, in the project folder claude keeps for this directory
sid=$(on_host 'ls -t ~/.claude/projects/*rs-live-tests-one/*.jsonl 2>/dev/null | head -1' | tr -d '\n'); sid=${sid##*/}; sid=${sid%.jsonl}
[ -n "$sid" ] && ok "found the conversation's id ($sid)" || bad "no transcript found for the first conversation"
"$RS" stop "$N" >/dev/null
if [ -n "$sid" ]; then
  expect "resume it, with no prompt" 0 "started" -- start "$N" rs-live-tests/one --mode default --resume "$sid"
  wait_idle 60 && ok "the resumed session is at its prompt" || bad "the resumed session never reached idle ($("$RS" idle "$N"))"
  [ "$(starts)" -ge 1 ] && ok "its hooks fire: a SessionStart was logged" || bad "no SessionStart logged: the send-confirm hooks aren't loaded"
  [ -z "$(box_text)" ] && ok "its prompt box reads empty" || bad "its prompt box reads: $(box_text | head -c 200)"
  p0=$(prompts); before=$("$RS" screen "$N" --lines 40 2>/dev/null | grep -io mauve-7 | wc -l | tr -d ' ')
  expect "ask it about the earlier turn" 0 sent -- send "$N" "What code word did I give you in my first message? Reply with that code word in lower case, and say nothing else."
  # the prompt event first: idle reads idle until the turn has started, so waiting for idle alone can return before the send landed
  for i in $(seq 1 60); do [ "$(prompts)" -gt "$p0" ] && break; sleep 1; done
  wait_idle 60; [ "$(prompts)" -gt "$p0" ] && ok "the send reached the turn (its prompt event fired)" || bad "no prompt event for the send"
  # The first reply is OK, not a word that could pass for the code word (a Haiku answered "noted" to "the code word I gave you" on one host, 2026-10-20).
  # The answer must add one more showing of the code word than the screen had before the ask (the resumed screen can already show it once or more), in either case (a Haiku answered "MAUVE-7" in capitals, 2026-10-20)
  said=0; for i in $(seq 1 45); do said=$("$RS" screen "$N" --lines 40 2>/dev/null | grep -io mauve-7 | wc -l | tr -d ' '); [ "$said" -gt "$before" ] && break; sleep 1; done
  [ "$said" -gt "$before" ] && ok "it remembers the earlier conversation" || bad "it doesn't remember the earlier conversation: the code word shows $said time(s) on screen after 45 s (was $before before the ask)"
fi

echo "== a draft in the prompt box: idle says typed, send refuses, and idle says idle again once it is cleared"
"$RS" stop "$N" >/dev/null
expect "start with no prompt" 0 "started $N" -- start "$N" rs-live-tests/one --mode default
wait_idle 60 && ok "reaches idle" || bad "never idle"
keys -l "'half typed words'"; sleep 1
expect "idle says typed (exit 6)" 6 typed -- idle "$N"
p0=$(prompts)
expect "send is refused, and says a draft is there" 5 "has a draft" -- send "$N" "Reply with the single word NOPE."
sleep 1; [ "$(prompts)" = "$p0" ] && ok "nothing reached the turn" || bad "a prompt event fired for the refused send"
keys C-c; sleep 1
wait_idle 30   # a state that changes after the step before it is waited for, not read once
expect "idle says idle again once the box is cleared" 0 idle -- idle "$N"

echo "== busy is seen, right after send"
"$RS" stop "$N" >/dev/null
expect "start in a mode that doesn't ask" 0 "bypass permissions on" -- start "$N" rs-live-tests/one --mode bypassPermissions
wait_idle 60   # start returns before the session is ready: the first send of a case waits for the prompt, not for luck
expect "send a slow task" 0 sent -- send "$N" "Use the Bash tool to run exactly: python3 -c 'import time; time.sleep(20)'"
expect "idle says busy straight after" 1 busy -- idle "$N"
saw_tool() { local i; for i in $(seq 1 30); do
  on_host "cat ~/.local/state/remote-session/$N.events" | grep -q ' PreToolUse$' && return 0; sleep 1; done; return 1; }
saw_tool && ok "hooks log the session's events" || bad "no PreToolUse in the hook log"
wake_case "a send while busy" true 0 queued 1 "Afterwards reply with the words QUEUED and OK joined by a hyphen."
# the reply is the only place QUEUED-OK appears whole: the message spells it out in two words
expect "the queued message was answered" 0 QUEUED-OK -- screen "$N" --lines 60
expect "send another slow task" 0 sent -- send "$N" "Use the Bash tool to run exactly: python3 -c 'import time; time.sleep(20)'"
expect "stop from busy exits claude" 0 "claude exited" -- stop "$N" ||
  { echo "  the screen stop killed:"; on_host "cat ~/.local/state/remote-session/$N.last-screen" | sed 's/^/    | /'; }

echo "== an interrupt by hand, which fires no hook"
expect "start again" 0 "started $N" -- start "$N" rs-live-tests/one --mode bypassPermissions
wait_idle 60   # start returns before the session is ready: the first send of a case waits for the prompt, not for luck
on_screen 60 -q -- '-- INSERT --' && bad "vim mode is on in the session" || ok "the editor is modeless (no vim)"
expect "send a long tool call" 0 sent -- send "$N" "Use the Bash tool to run exactly: python3 -c 'import time; time.sleep(60)'"
saw_tool; sleep 2; on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} send-keys -t rs-$N C-c"
# one read at a fixed delay failed at load 30 before Claude redrew; a caller polls, so the test waits as one would. A
# screen that never reads idle still fails, and prints itself
sleep 2; wait_idle 30
expect "idle sees the interrupt" 0 idle -- idle "$N"
"$RS" stop "$N" >/dev/null
expect "restart the same name" 0 "started $N" -- start "$N" rs-live-tests/one --mode default
wait_idle 60   # start returns before the session is ready: the first send of a case waits for the prompt, not for luck
expect "multi-line message arrives as one" 0 sent -- send "$N" "Line one of one message.
Line two. Reply with the word TWO-LINES."
wait_idle 60; expect "reply to the multi-line message" 0 TWO-LINES -- screen "$N" --lines 60

# a message long enough that Claude Code shows it as "[Pasted text #n +60 lines]". The turn must get it whole (the session's
# transcript holds what the turn was given, so that is compared byte for byte), once, and leave the box empty
long_paste_text() {
  printf 'LPSTART %s %s\n' "$N" "$(date +%s)"
  local i; for i in $(seq 1 60); do printf 'line %02d: the quick brown fox jumps over the lazy dog, 0123456789 {braces} "quotes" $dollar `tick` \\slash\n' "$i"; done
  printf 'Reply with the words LONGPASTE and OK joined by a hyphen.'
}
# long_paste_given <text>: how many user turns in this run's transcripts start with the marker, how many of them equal <text>, and how many were stored collapsed
long_paste_given() {
  local b64; b64=$(printf '%s' "$1" | base64 | tr -d '\n')
  on_host "python3 - $b64 <<'PY'
import base64, glob, json, os, re, sys, time
want = base64.b64decode(sys.argv[1]).decode()
marker = want.split(chr(10))[0]
seen = same = pasted = 0
for f in glob.glob(os.path.expanduser('~/.claude/projects/*/*.jsonl')):
    if os.path.getmtime(f) < time.time() - 3600: continue
    for line in open(f, errors='replace'):
        if marker not in line: continue
        try: d = json.loads(line)
        except ValueError: continue
        m = d.get('message') or {}
        if d.get('type') != 'user' or m.get('role') != 'user': continue
        c = m.get('content')
        if isinstance(c, list): c = ''.join(x.get('text', '') for x in c if isinstance(x, dict) and x.get('type') == 'text')
        # Claude Code stores a collapsed paste inside a pasted_content tag pair, which is also how this test knows the
        # message was collapsed; a message it did not collapse would be stored as it was typed (no double quotes in here:
        # this script sits inside a double-quoted host command)
        w = re.match(r'\s*<pasted_content id=\x22(\w+)\x22>\n(.*)\n</pasted_content id=\x22\1\x22>\s*$', c, re.S) if isinstance(c, str) else None
        if w: c = w.group(2)
        if isinstance(c, str) and c.startswith(marker):
            seen += 1; same += c == want; pasted += bool(w)
print('seen=%d same=%d pasted=%d' % (seen, same, pasted))
PY"
}
LP=$(long_paste_text)
wake_case "a long message" true 0 sent 1 "$LP"
got=$(long_paste_given "$LP" | tail -1)
[ "$got" = "seen=1 same=1 pasted=1" ] && ok "the long message was collapsed and reached the turn whole, byte for byte" || bad "the long message in the transcript: $got (want seen=1 same=1 pasted=1)"
# the reply is the only place LONGPASTE-OK appears whole: the message spells it out in words
expect "and the turn answered it" 0 LONGPASTE-OK -- screen "$N" --lines 60

echo "== a permission prompt"
expect "ask for a shell command" 0 sent -- send "$N" "Use the Bash tool to run exactly this one command, unchanged: python3 -c 'import time, pathlib; time.sleep(20); pathlib.Path(\"newdir\").mkdir(); pathlib.Path(\"newdir/f\").touch()'"
for i in $(seq 1 60); do [ "$("$RS" idle "$N" 2>/dev/null)" = permission ] && break; sleep 1; done
expect "idle says permission" 2 permission -- idle "$N"
expect "send refuses at a permission prompt" 5 "approve or deny" -- send "$N" "hello"
expect "approve --expect refuses a dialog without the text" 5 "doesn't ask for exactly" -- approve "$N" --expect "rm -rf"
expect "approve a slow command returns at once, with the dialog" 0 "time.sleep(20)" -- approve "$N" --expect "python3 -c 'import time, pathlib; time.sleep(20); pathlib.Path(\"newdir\").mkdir(); pathlib.Path(\"newdir/f\").touch()'"
expect "idle is busy while it runs" 1 busy -- idle "$N"
# wait for the file, not for idle: Claude may run the command in the background and end its turn
wait_idle 90; on_host "for i in \$(seq 1 120); do [ -e $R/rs-live-tests/one/newdir/f ] && exit 0; sleep 1; done; exit 1" && ok "the approved command ran to the end" || bad "newdir/f missing after approve ($("$RS" idle "$N"))"
expect "approve refuses when there's no prompt" 5 "not at a permission prompt" -- approve "$N"
expect "ask for another" 0 sent -- send "$N" "Use the Bash tool to run: mkdir -p denied && touch denied/f"
for i in $(seq 1 60); do [ "$("$RS" idle "$N" 2>/dev/null)" = permission ] && break; sleep 1; done
expect "deny answers it" 0 denied -- deny "$N"
# what the turn does after a deny is the model's (2.1.296 may go on), so wait for idle as a caller would
for i in $(seq 1 60); do [ "$("$RS" idle "$N" 2>/dev/null)" = idle ] && break; sleep 1; done
expect "idle after deny" 0 idle -- idle "$N"
on_host "test ! -e $R/rs-live-tests/one/denied" && ok "the denied command didn't run" || bad "denied dir exists"
expect "ask a third time" 0 sent -- send "$N" "Use the Bash tool to run: mkdir -p third"
for i in $(seq 1 60); do [ "$("$RS" idle "$N" 2>/dev/null)" = permission ] && break; sleep 1; done
expect "list shows it" 0 "$N permission" -- list

echo "== stop and refusals"
expect "stop from a permission prompt" 0 "stopped $N" -- stop "$N"
expect "idle says missing after stop" 4 missing -- idle "$N"
expect "send to a stopped session refuses" 5 missing -- send "$N" "hello"
expect "a dir outside the home and runs folders is refused" 5 "outside" -- start "$N" /tmp/elsewhere --mode default
expect "a bad name is refused" 5 "lowercase slug" -- start "Bad_Name" x --mode default
expect "start with no mode is refused" 64 "--mode is required" -- start "$N" x
expect "start then stop from idle" 0 "started $N" -- start "$N" rs-live-tests/two --mode default
expect "a second start of a running name is refused" 5 "already running" -- start "$N" rs-live-tests/two --mode default
expect "/clear is sent without waiting for a prompt event" 0 "a slash command" -- send "$N" /clear
wait_idle 30   # a state that changes after the step before it (/clear ends and restarts the session) is waited for, not read once
expect "idle after /clear" 0 idle -- idle "$N"
wake_case "a send while a dialog is open" open_dialog 9 "dialog open" 0 "Reply with the word WAKE-DIALOG."
wake_case "the next send, once the dialog is closed" close_dialog 0 sent 1 "Reply with the word WAKE-AFTER."
wake_case "a send while a turn runs" busy_turn 0 "queued (it was busy)" 1 "Reply with the word WAKE-BUSY." 1
wake_case "a send straight after /compact finishes" compact_done 0 sent 1 "Reply with the word WAKE-COMPACTED."
# either word stands here: a message sent while /compact runs is held by Claude and submitted when the compaction ends, so send may see its prompt event ("sent") or a tool event first ("queued")
wake_case "a send while /compact still runs" compact_running 0 "sent|queued" 1 "Reply with the word WAKE-COMPACTING." 1
typed_case "a send starting with / (a path, not a command)" true 0 "a slash command" 1 "/notes.txt is a file I mean; reply with the word WAKE-SLASH."
typed_case "a send starting with @ and a file's whole name" at_file 0 sent 1 "@atfile.txt reply with the word WAKE-AT-FILE."
wait_screen 30 60 -q 'Read atfile.txt' && ok "the @ file was read" || bad "the @ file wasn't read"
typed_case "a send starting with @ and part of a file's name" at_file 0 sent 1 "@atfi reply with the word WAKE-AT-PART."
# the owner types a few words into the box and has not pressed Enter: send must refuse, say a draft is there, and leave
# it as it was. The turn count (wake_case) and the box text (here) show nothing was added or submitted
type_draft() { on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} send-keys -t \"=rs-$N:\" -l 'half a thought the owner is typing'"; sleep 1; }
clear_draft() { keys C-u; sleep 1; }
wake_case "a send over the owner's draft" type_draft 5 "draft" 0 "Reply with the word WAKE-DRAFT."
[ "$(box_text | sed 's/[ \t]*$//')" = "half a thought the owner is typing" ] && ok "the owner's draft is still there, byte for byte" || bad "the box holds: $(box_text | head -c 200)"
wake_case "the next send, once the draft is cleared" clear_draft 0 sent 1 "Reply with the word WAKE-CLEARED."
echo "== reload"
# reload: /reload-plugins only to an idle session with an empty prompt, and a session remote-session didn't start is found too.
# The slash command fires no prompt event, so the count must not move; the screen shows "Reloaded".
tmx() { on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} $*"; }
p0=$(prompts)
expect "reload one session: reloaded" 0 "$N: reloaded" -- reload "$N"
[ "$(prompts)" = "$p0" ] && ok "reload fires no prompt event" || bad "reload fired a prompt event"
[ -z "$(box_text)" ] && ok "reload leaves the prompt box empty" || bad "reload left in the box: $(box_text | head -c 200)"
# two reloads at once: one typer at a time, so neither can leave its text in the box. One that arrives while the other types is
# skipped; one that arrives after the Enter may reload again
"$RS" reload "$N" > "/tmp/$N.reload-a" 2>&1 & ra_pid=$!
"$RS" reload "$N" > "/tmp/$N.reload-b" 2>&1 & rb_pid=$!
wait "$ra_pid"; ra=$?; wait "$rb_pid"; rb=$?
both="$(cat "/tmp/$N.reload-a") ($ra) | $(cat "/tmp/$N.reload-b") ($rb)"; rm -f "/tmp/$N.reload-a" "/tmp/$N.reload-b"
grep -q "$N: reloaded" <<<"$both" && ! grep -qE 'unconfirmed|typed during' <<<"$both" && [ "$ra" -le 1 ] && [ "$rb" -le 1 ] && ok "two reloads at once: $both" || bad "two reloads at once: $both"
sleep 3; [ -z "$(box_text)" ] && ok "two reloads at once leave no draft" || bad "two reloads at once left in the box: $(box_text | head -c 200)"
keys -l /reload-plugins/reload-plugins; sleep 1
expect "reload clears a stuck /reload-plugins/reload-plugins" 0 "$N: reloaded" -- reload "$N"
[ -z "$(box_text)" ] && ok "the stuck text is gone" || bad "still in the box: $(box_text | head -c 200)"
# a shell with no socket set (a phone's runner) finds the session on this run's server through tmux-socket-also, and not without it
if [ -n "$own_sock" ]; then
  acfg=$(mktemp -d); mkdir -p "$acfg/remote-session"
  out=$(env -u REMOTE_SESSION_TMUX_SOCKET -u TMUX XDG_CONFIG_HOME="$acfg" "$RS" reload "$N" 2>&1); rc=$?
  [ "$rc" = 5 ] && grep -q "$N is missing" <<<"$out" && ok "no socket set, no tmux-socket-also: missing" || bad "without tmux-socket-also: exit $rc: $out"
  echo "$own_sock" > "$acfg/remote-session/tmux-socket-also"
  out=$(env -u REMOTE_SESSION_TMUX_SOCKET -u TMUX XDG_CONFIG_HOME="$acfg" "$RS" reload "$N" 2>&1); rc=$?
  [ "$rc" = 0 ] && grep -q "$N: reloaded" <<<"$out" && ok "no socket set, tmux-socket-also: reload reaches the session on the second server" || bad "with tmux-socket-also: exit $rc: $out"
  rm -rf "$acfg"
fi
keys -l draft-text; sleep 1
expect "reload over a draft is skipped" 1 "a draft is in the prompt" -- reload "$N"
[ "$(box_text | LC_ALL=C awk '{ sub(/([ \t]|\302\240)+$/, "") } 1')" = draft-text ] && ok "the draft is as it was" || bad "the draft changed: $(box_text | head -c 200)"
keys C-u; sleep 1
# --all reaches every Claude Code pane on the servers it is given, so it runs only on the server this run made (own_sock): never the
# default server, and never one the caller named (a caller's session exports REMOTE_SESSION_TMUX_SOCKET=shared, and --all there sent
# /reload-plugins to every idle session on that server, the owner's included, on every run)
if [ -z "$own_sock" ]; then echo "  skip  reload --all: this run is on a server it did not make (the default server or REMOTE_SESSION_TMUX_SOCKET=${REMOTE_SESSION_TMUX_SOCKET:-}), where --all would reach other people's sessions"
else
H=hand-$N
tmx "new-session -d -s $H -x 200 -y 50 -c $R/rs-live-tests/two 'claude --model haiku'" >/dev/null 2>&1
for i in $(seq 1 40); do tmx "capture-pane -p -t =$H:" 2>/dev/null | grep -q '❯' && break; sleep 1; done
tmx "send-keys -t =$H: -l 'Reply with the word HAND-OK.'" ; sleep 1; tmx "send-keys -t =$H: Enter"
for i in $(seq 1 60); do [ "$(tmx "capture-pane -p -t =$H:" 2>/dev/null | grep -c HAND-OK)" -ge 2 ] && break; sleep 1; done; sleep 3
# wait for the hand-run claude's own done line (up to 90 s), then reload --all once: a retry loop would send /reload-plugins to this
# test's own session again on every pass. A hand-run claude has no hook log, so remote-session reads its screen for the same line
for i in $(seq 1 90); do tmx "capture-pane -p -t =$H:" 2>/dev/null | grep -qE ' · done [0-9]+:[0-9][0-9] [AP]M' && break; sleep 1; done
out=$("$RS" reload --all --socket "$own_sock" --no-default 2>&1); rc=$?
grep -q "^$H:.*: reloaded" <<<"$out" && ok "reload --all finds a claude remote-session didn't start" || bad "reload --all missed $H: $(tr '\n' ' ' <<<"$out" | head -c 300) | its screen: $(tmx "capture-pane -p -t =$H:" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -6 | tr '\n' '|' | head -c 500)"
# --all reaches only the server this test made ($N and $H); a skipped session exits 0, and exit 5 is no server, a refused paste or an unconfirmed reload. So ours is reloaded only with exit 0
grep -Eq "^$N( \[[^]]*\])?: reloaded" <<<"$out" && [ "$rc" = 0 ] && ok "reload --all reloads its own session too, exit 0" || bad "reload --all: exit $rc: $(tr '\n' ' ' <<<"$out" | head -c 300)"
tmx "send-keys -t =$H: C-c" >/dev/null 2>&1; sleep 1; tmx "kill-session -t =$H" >/dev/null 2>&1
fi
lost_enter_case
expect "/help is sent too, though it fires no event" 0 "a slash command" -- send "$N" /help
sleep 1; on_screen 60 -qE '[Ee]sc to (cancel|close)' && ok "/help ran: its dialog is open" || bad "/help sent on purpose didn't open its dialog"
expect "stop with a dialog open still exits claude" 0 "claude exited" -- stop "$N"
echo "== a dim suggested prompt is not typed text"
# remote-session turns prompt suggestions off in the sessions it starts, but a session it didn't start (another launcher's, a
# hand-run claude) may have them on. Suggestions off: a fresh box holds only Claude's dim placeholder. Suggestions on: the
# box holds a dim suggestion after a reply. Either way idle reads idle, the box reads empty, and a send is not refused
expect "start with no prompt, suggestions off" 0 "started $N" -- start "$N" rs-live-tests/two --mode default --no-remote-control
settle
[ -z "$(box_text)" ] && ok "suggestions off: the fresh box reads empty, whatever placeholder it draws" || bad "suggestions off: the box holds: $(box_text | head -c 200)"
wait_idle 30   # a state that changes after the step before it is waited for, not read once
expect "suggestions off: idle" 0 idle -- idle "$N"
expect "suggestions off: stop" 0 "claude exited" -- stop "$N"
# dim_text: the dim text on the last prompt line, from the escape codes (empty when none)
dim_text() { on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} capture-pane -p -e -t \"=rs-$N:\"" \
  | LC_ALL=C awk '/❯/ { s = ""; if (match($0, /\033\[2m[^\033]+/)) s = substr($0, RSTART + 4, RLENGTH - 4) } END { print s }'; }
# a session like the ones remote-session starts, but with suggestions on: start's own settings file with
# promptSuggestionEnabled true, and no CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION in the environment
dim_on_setup() {
  on_host "S=\$HOME/.local/state/remote-session; sed 's/\"promptSuggestionEnabled\":false/\"promptSuggestionEnabled\":true/' \$S/reply-hooks.json > \$S/$N.dim.json; : > \$S/$N.events
    tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} new-session -d -s rs-$N -x 200 -y 50 -c $R/rs-live-tests/two \
      \"env -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION RS_EVENTS=\$S/$N.events DISABLE_AUTOUPDATER=1 claude --model haiku --permission-mode default --settings \$S/$N.dim.json\""
  on_host "grep -q '\"promptSuggestionEnabled\":true' \$HOME/.local/state/remote-session/$N.dim.json" || bad "the settings copy for suggestions on didn't take (no promptSuggestionEnabled:true)"
  local i; for i in $(seq 1 60); do on_screen 20 -q '^❯' && break; sleep 1; done; sleep 2
  wait_idle 60   # the prompt is drawn a moment before the state reads idle
}
N0=$N; N=$N0-dim
dim_on_setup
# Claude draws no suggestion after a first one-word reply (seen 2.1.303), so the session takes two turns
p0=$(prompts)
expect "suggestions on: a first turn" 0 sent -- send "$N" "Reply with the single word PONG."
# the prompt event first: a "queued" send returns before its own event is logged, and idle reads idle until the turn has started
for i in $(seq 1 60); do [ "$(prompts)" -gt "$p0" ] && break; sleep 1; done
wait_idle 60; sleep 2   # a short settle, so a second delivery would show in the count below
# a lost PONG would make the next send the first turn, where no suggestion is drawn and the case would skip, not fail
[ "$(prompts)" = "$((p0 + 1))" ] && ok "suggestions on: the first turn reached the session once" || bad "suggestions on: the first turn's prompt count is $(prompts), want $((p0 + 1))"
expect "suggestions on: a second turn that invites a follow-up" 0 sent -- send "$N" "In two short lines, suggest a small shell script idea and ask me which I want."
wait_idle 90
sug=""; for i in $(seq 1 45); do sug=$(dim_text); [ -n "$sug" ] && break; sleep 1; done
if [ -n "$sug" ]; then
  ok "suggestions on: Claude drew a dim suggestion in the box ($sug)"
  wait_idle 30   # a state that changes after the step before it is waited for, not read once
  expect "suggestions on: idle" 0 idle -- idle "$N"
  [ -z "$(box_text)" ] && ok "suggestions on: the box reads empty, not as typed text" || bad "suggestions on: the box reads: $(box_text | head -c 200)"
  wake_case "a send over a dim suggestion" true 0 sent 1 "Reply with the word WAKE-DIM."
else
  echo "  skip  suggestions on: Claude drew no suggestion in 45s, so there is nothing to read as text"
fi
"$RS" stop "$N" >/dev/null 2>&1; on_host "rm -f ~/.local/state/remote-session/$N.events ~/.local/state/remote-session/$N.dim.json"
N=$N0
expect "list with no sessions exits 0" 0 "" -- list
# --tmux-name and --session-name: the tmux session is named as asked, with no rs- one beside it, the name reaches send, idle
# and stop, and Claude Code records its own -n name (a customTitle line in the session's transcript, which a start with a
# prompt writes within a few seconds)
TN=names-${N#rs-live-}
SN="Live Names $N"
expect "start with --tmux-name and --session-name" 0 "started $TN" -- start "$TN" rs-live-tests/two --mode default --tmux-name "$TN" --session-name "$SN" "Reply with the word NAMED."
on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} has-session -t =$TN" >/dev/null 2>&1 && ! on_host "tmux ${REMOTE_SESSION_TMUX_SOCKET:+-L $REMOTE_SESSION_TMUX_SOCKET} has-session -t =rs-$TN" >/dev/null 2>&1 \
  && ok "the tmux session is $TN, and there is no rs-$TN" || bad "tmux names: no $TN, or an rs-$TN beside it"
for i in $(seq 1 60); do
  on_host "grep -l '\"customTitle\":\"$SN\"' ~/.claude/projects/*rs-live-tests-two/*.jsonl 2>/dev/null" | grep -q . && break; sleep 1; done
[ "$i" -lt 60 ] && ok "Claude Code records the name '$SN'" || bad "no customTitle '$SN' in the transcripts of rs-live-tests/two"
for i in $(seq 1 90); do "$RS" idle "$TN" >/dev/null 2>&1; rc=$?; [ "$rc" = 0 ] && break; sleep 1; done
[ "$rc" = 0 ] && ok "idle takes the tmux name, and the session finishes its turn" || bad "idle $TN: exit $rc after 90 s"
expect "stop takes the tmux name" 0 "stopped $TN" -- stop "$TN"
# The mode guard needs a model without auto mode. Haiku was that model until Claude Code 2.1.284
# gave it one (seen 2026-09-29), so when auto mode starts, the guard goes unexercised here.
# debt: no model lacks auto mode now; the guard is untested live until one does, or until the
# test can fake the mode line (a stub claude on the host would do it).
out=$("$RS" start "$N" rs-live-tests/two --mode auto 2>&1); rc=$?
if [ "$rc" = 5 ] && grep -q "asked for --mode auto" <<<"$out"; then
  ok "a mode the model can't give is refused"
  expect "and its session is gone" 4 missing -- idle "$N"
elif [ "$rc" = 0 ] && grep -q "auto mode on" <<<"$out"; then
  "$RS" stop "$N" >/dev/null 2>&1
  echo "  skip  the mode guard: Haiku now has auto mode, so nothing triggers it"
else
  bad "start --mode auto: exit $rc: $(tr '\n' ' ' <<<"$out")"
fi
REMOTE_SESSION_HOST=no-such-host.invalid "$RS" idle "$N" >/dev/null 2>&1; rc=$?
[ "$rc" = 5 ] && ok "an unreachable host is 5, not a state" || bad "unreachable host exit $rc (want 5)"

echo "== preflight"
expect "preflight passes on the real account" 0 "answers" -- preflight
expect "preflight catches a wrong model" 5 "FAIL  model claude-no-such-model" -- preflight --model claude-no-such-model
# an unauthenticated home: no .credentials.json, and a .profile that sources nothing
# holding a token. Both auth mechanisms are absent, so `claude auth status` says false.
on_host 'H=/tmp/rs-untrusted; rm -rf $H; mkdir -p $H; cp ~/.profile $H/.profile
  python3 -c "import json; d=json.load(open(\"$HOME/.claude.json\")); d[\"projects\"]={}; json.dump(d, open(\"$H/.claude.json\",\"w\"))"'
expect "preflight catches a home that is not logged in" 5 "FAIL  not logged in" -- preflight --home /tmp/rs-untrusted
expect "preflight catches a missing folder trust" 5 "FAIL  no folder trust" -- preflight --home /tmp/rs-untrusted

echo "== $pass passed, $fail failed"
# a pass records the Claude Code version it ran on, where the host is; `start` warns when the host's version is another
if [ "$fail" = 0 ]; then
  cv=$(on_host "bash -lc 'claude --version'" 2>/dev/null | grep -m1 -E '[0-9]+\.[0-9]+\.[0-9]+')
  [ -z "$cv" ] || { on_host "mkdir -p ~/.local/state/remote-session && printf '%s\n' '$cv' > ~/.local/state/remote-session/live-passed-version" \
    && echo "recorded: live.sh passed on $cv"; }
fi
[ "$fail" = 0 ]
