#!/usr/bin/env bash
# integration-reload.sh: `remote-session reload <name>` and `reload --all` send /reload-plugins only to a Claude Code pane that is
# idle with an empty prompt, never over a draft, into a dialog or mid-turn, confirm "Reloaded" on the screen, and print
# one line per session. A fake claude draws the prompt box in each state in a throwaway tmux server (TMUX_TMPDIR, its
# own HOME), including one on a second server and one in a session remote-session didn't start; a fake ssh runs the
# host-side script here. Runs offline. Usage: tests/integration-reload.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
t=$(cd "$(mktemp -d)" && pwd -P); trap 'rs_tmux_end default other third fourth late slow flick; rm -rf "$t"' EXIT
# rs_tmux_dir first: it drops a caller's REMOTE_SESSION_* settings, so the ones this test needs are set after it
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET
rs_tmux_dir; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_fake_ssh
cp "$(dirname "$0")/fixtures-dialog/help.screen" "$t/dialog.screen"
cp "$(dirname "$0")/fixtures-dialog/askuserquestion.screen" "$t/askq.screen"
cp "$(dirname "$0")/fixtures-dialog/rc-menu-continue.screen" "$t/rcmenu.screen"
# a fake claude whose screen is set by FAKE_STATE: idle (a done line and an empty box), busy (a spinner, no done line),
# draft (text in the box), dialog (Esc to cancel). It reads lines; /reload-plugins prints "Reloaded: 1 plugin" (or nothing
# with FAKE_NO_RELOAD) and every line it gets is appended to $FAKE_LOG, so a double send shows
# the pane's program must read as "claude" (a script would read as bash): the script runs under a copy of bash named claude (a link would read as bash to tmux on a Mac; see rs_claude_copy)
rs_claude_copy bashcopy "$t/real/claude"
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake-claude.sh"
cat > "$t/fake-claude.sh" <<'EOS'
[ "${1:-}" = --version ] && { echo "9.9.9 (fake)"; exit 0; }
# bash 3.2 (a Mac's /bin/bash) takes read -t in whole seconds only, and refuses 0.1 or 0.2 outright
T1=0.1 T2=0.2; [ "${BASH_VERSINFO[0]}" -ge 4 ] || T1=1 T2=1
[ -z "${RS_EVENTS:-}" ] || echo "$(date +%s) SessionStart" >> "$RS_EVENTS"
bar=────────────────────────────────────────
draw() { clear; local st=$FAKE_STATE n=${reloaded:-0} dn=${FAKE_DONE:-$(date '+%I:%M %p')}; [ ! -f "$FAKE_LOG.state" ] || st=$(cat "$FAKE_LOG.state")
  case $st in
    idle) printf '  ✻ Worked for 2s · done %s\n\n%s\n❯ %s\n%s\n  ⏸ manual mode on\n' "$dn" "$bar" "$buf" "$bar" ;;
    busy) printf '  ✻ Thinking…\n\n%s\n❯ %s\n%s\n  esc to interrupt\n' "$bar" "$buf" "$bar" ;;
    draft) printf '  ✻ Worked for 2s · done %s\n\n%s\n❯ half a thought%s\n%s\n  ⏸ manual mode on\n' "$dn" "$bar" "$buf" "$bar" ;;
    dialog) cat "$FAKE_DIALOG_SCREEN" ;;   # a real capture of /help: the dialog takes the place of the prompt box and ends the pane with "Esc to cancel"
    rcmenu) cat "$FAKE_RCMENU_SCREEN" ;;   # a real capture of the /remote-control menu, which ends "Esc to continue"
    askq) cat "$FAKE_ASKQ_SCREEN" ;;   # a real capture of AskUserQuestion, up in the middle of a turn
    quoted) printf '❯ what does it say\n⏺ The dialog ends with "Esc to cancel", so look for those words.\n  ✻ Worked for 2s · done %s\n\n%s\n❯ %s\n%s\n  ⏸ manual mode on\n' "$dn" "$bar" "$buf" "$bar" ;;
  esac; while [ "$n" -gt 0 ]; do echo "  Reloaded: 1 plugin"; n=$((n - 1)); done; }
buf=""
trap 'buf=""; draw' INT   # Ctrl-C empties the box, as it does in Claude Code
draw
while :; do
  IFS= read -rsn1 ch || { [ $? -gt 128 ] && continue; break; }
  if [ -z "$ch" ]; then   # Enter
    echo "$buf" >> "$FAKE_LOG"
    [ "$buf" = /reload-plugins ] && [ -z "${FAKE_NO_RELOAD:-}" ] && reloaded=$((${reloaded:-0} + 1))
    buf=""
  else
    buf+=$ch
    # FAKE_LATE=N: a slow host, where the pasted text takes N seconds to show in the box (take the whole paste, then wait)
    [ -z "${FAKE_LATE:-}" ] || { : > "$FAKE_LOG.got"; while IFS= read -rsn1 -t "$T1" more; do buf+=$more; done; sleep "$FAKE_LATE"; }   # hold: the fake's own delay, a slow draw
    [ -z "${FAKE_TYPE:-}" ] || [ "$buf" != /reload-plugins ] || buf+=x   # a person typing right after the paste
    [ -z "${FAKE_DOUBLE:-}" ] || [ "$buf" != /reload-plugins ] || buf+=$buf   # a second paste of the same words on top of this one
    # FAKE_FLICKER=1: one frame of other text (zz) for 0.3s after the whole paste, then the pasted text (a transient redraw)
    [ -z "${FAKE_FLICKER:-}" ] || [ "$buf" != /reload-plugins ] || { real=$buf; buf=zz; draw; sleep 0.3; buf=$real; }   # hold: the fake's own delay
  fi
  draw
done
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { "$here/remote-session" "$@" 2>&1; }
# a session of this script's own (hook log and all), in a state
# (a running tmux server hands a new session its own environment, not the caller's, so the server's is set first)
own() { local v; for v in FAKE_STATE=idle FAKE_LOG=$t/log-$1 FAKE_NO_RELOAD=${FAKE_NO_RELOAD:-} FAKE_TYPE= FAKE_LATE=${FAKE_LATE:-} FAKE_DOUBLE=${FAKE_DOUBLE:-} FAKE_DONE= FAKE_DIALOG_SCREEN=$t/dialog.screen FAKE_ASKQ_SCREEN=$t/askq.screen FAKE_RCMENU_SCREEN=$t/rcmenu.screen; do tmux set-environment -g "${v%%=*}" "${v#*=}" 2>/dev/null; done
  FAKE_STATE=idle FAKE_LOG=$t/log-$1 rs start "$1" run --mode default --no-remote-control >/dev/null
  # start waits for a prompt, so a session begins idle; its screen is then set by a state file and a blank line
  [ "$2" = idle ] || { echo "$2" > "$t/log-$1.state"; tmux send-keys -t "=rs-$1:" Enter
    poll shows "" "rs-$1" "$(stateshows "$2")" || bad "$1 never showed its $2 screen"; }; }
# a session made by hand, on the default server or the named one (exec, so the pane's program is claude and not the shell
# that starts it: a shell running a command without job control stays the foreground process)
foreign() { local sock=$1 name=$2 st=$3; shift 3
  tmux ${sock:+-L "$sock"} new-session -d -s "$name" -x 200 -y 50 "FAKE_STATE=$st FAKE_NO_RELOAD= FAKE_TYPE=${FAKE_TYPE:-} FAKE_LATE=${FAKE_LATE:-} FAKE_FLICKER=${FAKE_FLICKER:-} FAKE_DONE='${FAKE_DONE:-}' FAKE_DIALOG_SCREEN=$t/dialog.screen FAKE_ASKQ_SCREEN=$t/askq.screen FAKE_RCMENU_SCREEN=$t/rcmenu.screen FAKE_LOG=$t/log-$name exec $*claude"; }
# poll <command>...: run it every 0.1s until it succeeds, for 15s at most (a draw we wait for, not a pause)
poll() { local i; for i in $(seq 1 150); do "$@" && return 0; sleep 0.1; done; return 1; }   # poll
# pane <socket> <session>: what the pane shows (tmux -u: without a UTF-8 locale tmux writes ❯ as _)
pane() { tmux -u ${1:+-L "$1"} capture-pane -p -t "=$2:" 2>/dev/null; }
# idle1said: reload --all's line for idle1 and what its pane shows, on one line, for a failure to carry
# (integration-reload fails on idle1 under load now and then, cause not yet known)
idle1said() { printf '[%s] pane [%s]' "$(grep '^idle1' <<<"$out" || echo 'no idle1 line')" "$(pane "" rs-idle1 | grep -v '^[[:space:]]*$' | tail -6 | tr '\n' '|')"; }
# drawn <socket> <session>: the fake claude has drawn its first screen (its prompt box)
drawn() { pane "$1" "$2" | grep -q '❯'; }
# shows <socket> <session> <text>: the pane shows that text
shows() { pane "$1" "$2" | grep -qF -- "$3"; }
# alldrawn <socket> <session>...: every one of those sessions has drawn
alldrawn() { local sock=$1 n; shift; for n in "$@"; do drawn "$sock" "$n" || return 1; done; }
# said <session> <text>: the fake's log for that session holds the line
said() { [ "$(logged "$1" "$2")" -ge 1 ]; }
# stateshows <state>: the text that state's screen carries
stateshows() { case $1 in draft) echo "half a thought" ;; dialog) echo "Esc to cancel" ;; rcmenu) echo "Esc to continue" ;; busy) echo "Thinking" ;; quoted) echo "what does it say" ;; askq) echo "AskUserQuestion" ;; esac; }
# idles <name>: remote-session reads that session as idle
idles() { [ "$(rs idle "$1")" = idle ]; }
logged() { grep -c "^$2\$" "$t/log-$1" 2>/dev/null || true; }
sent() { [ -f "$t/log-$1" ] || { echo 0; return; }; grep -c '^/reload-plugins$' "$t/log-$1" || true; }

echo "== reload <name>: an idle session with an empty prompt"
own idle1 idle; poll idles idle1 || bad "idle1 never read idle"
out=$(rs reload idle1); rc=$?
[ "$rc" = 0 ] && grep -q '^idle1: reloaded$' <<<"$out" && [ "$(sent idle1)" = 1 ] && ok "reloaded, and typed once" || bad "exit $rc: $out (sent $(sent idle1)) $(idle1said)"

echo "== reload <name> will not type over a draft or into a dialog (mid-turn is the hand-busy pane below, read by its screen)"
why() { case $1 in draft) echo "a draft is in the prompt" ;; *) echo "a dialog is open" ;; esac; }
for st in draft dialog rcmenu; do
  own "s-$st" "$st"
  out=$(rs reload "s-$st"); rc=$?
  [ "$rc" = 1 ] && grep -q "^s-$st: skipped.*$(why "$st")" <<<"$out" && [ "$(sent "s-$st")" = 0 ] && ok "$st: skipped, nothing typed ($out)" || bad "$st: exit $rc: $out (sent $(sent "s-$st"))"
done
out=$(rs reload no-such); rc=$?
[ "$rc" = 5 ] && ok "a name that isn't running fails" || bad "no-such: exit $rc: $out"

echo "== a reload nobody confirms is typed once"
FAKE_NO_RELOAD=1 own quiet idle; poll idles quiet || bad "quiet never read idle"
out=$(rs reload quiet); rc=$?
[ "$rc" = 5 ] && grep -q '^quiet: unconfirmed' <<<"$out" && [ "$(sent quiet)" = 1 ] && ok "unconfirmed, exit 5, sent once" || bad "exit $rc: $out (sent $(sent quiet))"

echo "== reload --all: every Claude Code pane, one line each"
foreign "" hand-idle idle; foreign "" hand-busy busy; foreign "" hand-draft draft; foreign "" hand-dialog dialog
# a claude whose pane reads as its version number (the native installer's name for it)
rs_claude_copy bashcopy "$t/real/9.9.9"
tmux new-session -d -s hand-version -x 200 -y 50 "FAKE_STATE=idle FAKE_NO_RELOAD= FAKE_TYPE= FAKE_DONE= FAKE_DIALOG_SCREEN=$t/dialog.screen FAKE_ASKQ_SCREEN=$t/askq.screen FAKE_LOG=$t/log-hand-version exec $t/real/9.9.9 $t/fake-claude.sh"
tmux new-session -d -s plain-shell "sleep 600"
foreign other other-idle idle
# every fake claude must have taken over its pane (until then the pane's program reads as the shell that starts it)
for i in $(seq 1 60); do
  n=$({ tmux list-panes -a -F '#{pane_current_command}'; tmux -L other list-panes -a -F '#{pane_current_command}'; } 2>/dev/null | grep -c '^bash$')
  [ "$n" = 0 ] && break; sleep 0.5; done   # poll
poll alldrawn "" hand-idle hand-busy hand-draft hand-version && poll shows "" hand-dialog "Esc to cancel" && poll alldrawn other other-idle || bad "a foreign session never drew its screen"
out=$(rs reload --all); rc=$?
echo "$out" | sed 's/^/    | /'
grep -q '^idle1: reloaded$' <<<"$out" && ok "its own idle session is reloaded" || bad "idle1 line: $(idle1said)"
grep -q '^hand-idle:[0-9.]*: reloaded$' <<<"$out" && [ "$(sent hand-idle)" = 1 ] && ok "a session it didn't start is reloaded, once" || bad "hand-idle: sent $(sent hand-idle)"
grep -q '^hand-busy:[0-9.]*: skipped' <<<"$out" && [ "$(sent hand-busy)" = 0 ] && ok "a busy one it didn't start is skipped" || bad "hand-busy"
grep -q '^hand-draft:[0-9.]*: skipped.*a draft is in the prompt' <<<"$out" && [ "$(sent hand-draft)" = 0 ] && ok "a draft it didn't start is left alone" || bad "hand-draft"
grep -q '^hand-dialog:[0-9.]*: skipped' <<<"$out" && [ "$(sent hand-dialog)" = 0 ] && ok "a dialog it didn't start is left alone" || bad "hand-dialog"
grep -q '^hand-version:[0-9.]*: reloaded$' <<<"$out" && [ "$(sent hand-version)" = 1 ] && ok "a claude that reads as its version number is reloaded" || bad "hand-version: sent $(sent hand-version)"
grep -q '^s-dialog: skipped' <<<"$out" && grep -q '^s-draft: skipped' <<<"$out" && ok "its own draft and dialog sessions are skipped" || bad "own skips"
grep -q '^plain-shell:[0-9.]*: not Claude Code' <<<"$out" && ok "a shell pane is named as not Claude Code" || bad "plain-shell line"
grep -q 'other-idle' <<<"$out" && bad "the second server was read without --socket" || ok "a second server is left alone without --socket"
[ "$(sent idle1)" = 2 ] && ok "idle1 got its second reload and no more" || bad "idle1 sent $(sent idle1)"
[ "$rc" = 5 ] && grep -q '^quiet: unconfirmed' <<<"$out" && ok "an unconfirmed session makes the run exit 5" || bad "all: exit $rc"

echo "== --socket reaches another server"
out=$(rs reload --all --socket other); rc=$?
grep -q '^other-idle:[0-9.]*.*\[other\]: reloaded$' <<<"$out" && [ "$(sent other-idle)" = 1 ] && ok "the named server's idle session is reloaded" || bad "other-idle: $out (sent $(sent other-idle))"

echo "== --no-default leaves the default server out"
before=$(sent idle1)
out=$(rs reload --all --no-default --socket other); rc=$?
[ "$(sent idle1)" = "$before" ] && ! grep -q '^idle1' <<<"$out" && grep -q '^other-idle:' <<<"$out" && ok "the default server's sessions are not touched" || bad "no-default: $out (idle1 sent $(sent idle1), was $before)"

echo "== a named server that isn't running"
out=$(rs reload --all --no-default --socket nosuch); rc=$?
[ "$rc" = 5 ] && grep -q '^\[nosuch\]: no tmux server' <<<"$out" && ok "a dead --socket is said, exit 5" || bad "nosuch: exit $rc: $out"

echo "== idle and send give an open dialog code 9, and keep 5 for every other refusal"
out=$(rs idle s-dialog); rc=$?
[ "$rc" = 9 ] && [ "$out" = dialog ] && ok "idle on a dialog prints dialog and exits 9" || bad "idle on a dialog: exit $rc: $out"
out=$(rs send s-dialog hello-d); rc=$?
[ "$rc" = 9 ] && grep -q 'has a dialog open (a /help, a menu); read it with screen, or stop' <<<"$out" && [ "$(logged s-dialog hello-d)" = 0 ] && ok "send into a dialog exits 9 with today's message, and types nothing" || bad "send into a dialog: exit $rc: $out (typed $(logged s-dialog hello-d))"
out=$(rs send s-draft hello-x); rc=$?
[ "$rc" = 5 ] && grep -q 'a draft in its prompt box' <<<"$out" && ok "send over a draft still exits 5" || bad "send over a draft: exit $rc: $out"
out=$(rs send no-such hello-x); rc=$?
[ "$rc" = 5 ] && ok "send to a session that isn't running still exits 5" || bad "send to no-such: exit $rc: $out"
own s-quoted quoted
out=$(rs idle s-quoted); rc=$?
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "Esc to cancel quoted in the transcript above the prompt box: idle reads idle" || bad "idle on quoted words: exit $rc: $out"
out=$(rs send s-quoted hello-q); rc=$?; poll said s-quoted hello-q || bad "s-quoted never got hello-q"
# the fake claude fires no prompt event, so send may end "no prompt event" (exit 5) after typing; what counts is that it typed and did not refuse for a dialog
[ "$rc" = 5 ] && grep -q 'sent, but no prompt event' <<<"$out" && ! grep -q 'has a dialog open' <<<"$out" && [ "$(logged s-quoted hello-q)" = 1 ] && ok "and send delivers (typed, no dialog refusal)" || bad "send on quoted words: exit $rc: $out (typed $(logged s-quoted hello-q))"
tmux kill-session -t =rs-s-quoted 2>/dev/null
# AskUserQuestion up mid-turn: the last hook event is its PreToolUse, so idle reads busy (1) because this session has no status file (with one, tests/integration-status-source.sh has it say question); send still refuses with 9
own s-askq askq
echo "$(( $(date +%s) - 30 )) PreToolUse" > "$HOME/.local/state/remote-session/s-askq.events"
out=$(rs idle s-askq); rc=$?
[ "$rc" = 1 ] && [ "$out" = busy ] && ok "AskUserQuestion mid-turn: idle reads busy, exit 1" || bad "idle on AskUserQuestion mid-turn: exit $rc: $out"
out=$(rs send s-askq hello-a); rc=$?
[ "$rc" = 9 ] && [ "$(logged s-askq hello-a)" = 0 ] && ok "send into AskUserQuestion mid-turn exits 9 and types nothing" || bad "send into AskUserQuestion: exit $rc: $out (typed $(logged s-askq hello-a))"
tmux kill-session -t =rs-s-askq 2>/dev/null

echo "== usage"
for a in "" "--all x" "--socket other" "a b" "--bogus"; do
  out=$(rs reload $a); rc=$?; [ "$rc" = 64 ] && ok "reload $a: usage (64)" || bad "reload $a: exit $rc: $out"
done
out=$(rs reload --all --socket ../etc); rc=$?; [ "$rc" = 64 ] && ok "a socket path is refused" || bad "socket path: exit $rc: $out"

echo "== a caller's own server (REMOTE_SESSION_TMUX_SOCKET and --socket) with --no-default reaches that server only"
# what tests/live.sh does, so its reload --all case never reaches the default server or another server (a caller's, say)
foreign fourth own-idle idle
poll drawn fourth own-idle || bad "own-idle never drew its prompt box"
b_idle1=$(sent idle1) b_other=$(sent other-idle)
out=$(REMOTE_SESSION_TMUX_SOCKET=fourth rs reload --all --socket fourth --no-default); rc=$?
grep -q 'own-idle' <<<"$out" && [ "$(sent own-idle)" = 1 ] && ok "the caller's own server's session is reloaded" || bad "own-idle: sent $(sent own-idle): $out"
[ "$(sent idle1)" = "$b_idle1" ] && [ "$(sent other-idle)" = "$b_other" ] && ! grep -qE '^(idle1|other-idle)' <<<"$out" && ok "the default server and another server are untouched (no line, nothing sent)" || bad "an unrelated server was reached: $out (idle1 sent $(sent idle1) was $b_idle1, other-idle sent $(sent other-idle) was $b_other)"

echo "== a paste that takes a second to show in the box (a slow host) is still reloaded, once"
FAKE_LATE=1 foreign late late-idle idle
poll drawn late late-idle || bad "late-idle never drew its prompt box"
out=$(rs reload --all --no-default --socket late); rc=$?
grep -q '^late-idle:[0-9.]*.*\[late\]: reloaded$' <<<"$out" && [ "$(sent late-idle)" = 1 ] && [ "$rc" = 0 ] && ok "a late-drawn paste: reloaded, typed once, exit 0" || bad "late-idle: exit $rc, sent $(sent late-idle): $out"

echo "== a paste that takes 20 seconds to show (longer than the old wait, 50 polls: about 6s unloaded, more under load) is still reloaded, once"
FAKE_LATE=20 foreign slow slow-idle idle
poll drawn slow slow-idle || bad "slow-idle never drew its prompt box"
out=$(rs reload --all --no-default --socket slow); rc=$?
grep -q '^slow-idle:[0-9.]*.*\[slow\]: reloaded$' <<<"$out" && [ "$(sent slow-idle)" = 1 ] && [ "$rc" = 0 ] && ok "a paste drawn after 20s: reloaded, typed once, exit 0" || bad "slow-idle: exit $rc, sent $(sent slow-idle): $out"

echo "== one frame of other text after the paste is ridden out, not read as someone typing"
# passes on the old code too (its 5s loop rode it over); it guards the early give-up on text that is not the paste
FAKE_FLICKER=1 foreign flick flick-idle idle
poll drawn flick flick-idle || bad "flick-idle never drew its prompt box"
out=$(rs reload --all --no-default --socket flick); rc=$?
grep -q '^flick-idle:[0-9.]*.*\[flick\]: reloaded$' <<<"$out" && ! grep -q 'someone typed' <<<"$out" && [ "$(sent flick-idle)" = 1 ] && [ "$rc" = 0 ] && ok "a 0.3s flicker of other text: reloaded, typed once, not 'someone typed'" || bad "flick-idle: exit $rc, sent $(sent flick-idle): $out"

echo "== a done line from the daytime reads as idle, and text typed after the paste is never sent"
# a session with no hook log has no event time to compare a done line with; a clock at the epoch reads 16:00 in
# some time zones, which used to read a 10:00 AM done line as older than the last event
FAKE_DONE="10:00 AM" foreign third hand-day idle
FAKE_TYPE=1 foreign third hand-type idle
poll alldrawn third hand-day hand-type || bad "a session on the third server never drew its prompt box"
t0=$SECONDS
out=$(TZ=America/Los_Angeles rs reload --all --no-default --socket third); rc=$?; took=$((SECONDS - t0))
grep -q '^\[third\] hand-day:[0-9.]*: reloaded$\|hand-day:[0-9.]* \[third\]: reloaded$' <<<"$out" && [ "$(sent hand-day)" = 1 ] && ok "a 10:00 AM done line in US Pacific time is idle, and reloaded" || bad "hand-day: sent $(sent hand-day): $out"
grep -q 'hand-type.*someone typed during the reload' <<<"$out" && [ "$(sent hand-type)" = 0 ] && [ "$rc" = 5 ] && ok "a character typed after the paste: not sent, said, exit 5" || bad "hand-type: exit $rc, sent $(sent hand-type): $out"
grep -q 'hand-type.*box=\[/reload-pluginsx\]' <<<"$out" && ok "the give-up line shows what the box held" || bad "hand-type: no box=[/reload-pluginsx] in: $out"
# the bar is the paste wait's own cap (30s): a give-up that waited it out takes at least that, and load alone has taken 9s here
[ "$took" -lt 30 ] && ok "the hand-typed give-up does not wait out the 30s cap (the whole reload --all took ${took}s)" || bad "reload --all on the third server took ${took}s"

echo "== two reloads of one session at once: one reloads, the other is skipped, and the box is left empty"
# the late draw holds the first paste off the screen while the second reload looks, so both saw an empty box and both pasted
# box <session>: what the session's prompt box holds
box() { pane "" "rs-$1" | grep '❯' | tail -1 | sed 's/^❯ *//; s/ *$//'; }
FAKE_LATE=10 own twice idle; poll idles twice || bad "twice never read idle"
rs reload twice > "$t/twice-a" & a=$!
poll test -e "$t/log-twice.got" || bad "the first reload's paste never reached the fake"   # pasted, not drawn yet
rs reload twice > "$t/twice-b" & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
both="$(cat "$t/twice-a") ($ra) | $(cat "$t/twice-b") ($rb)"
[ "$(printf '%s\n' "$ra" "$rb" | sort | tr '\n' ' ')" = "0 1 " ] && grep -qh '^twice: reloaded$' "$t/twice-a" "$t/twice-b" \
  && grep -qh '^twice: skipped (another remote-session is typing into it)$' "$t/twice-a" "$t/twice-b" && ok "one reloaded (0), one skipped (1): $both" || bad "two reloads at once: $both"
[ "$(sent twice)" = 1 ] && [ -z "$(box twice)" ] && ok "typed once, and the box is empty" || bad "twice: sent $(sent twice), box [$(box twice)]"

echo "== a box left holding only /reload-plugins is cleared and reloaded; a person's text is left alone"
# typed <session> <text>: that text typed into the session's box, not sent
typed() { tmux send-keys -t "=rs-$1:" -l "$2"; poll shows "" "rs-$1" "$2" || bad "$1 never showed [$2]"; }
own stuck idle; poll idles stuck || bad "stuck never read idle"
typed stuck /reload-plugins/reload-plugins
out=$(rs reload stuck); rc=$?
[ "$rc" = 0 ] && grep -q '^stuck: reloaded$' <<<"$out" && [ "$(sent stuck)" = 1 ] && [ "$(logged stuck /reload-plugins/reload-plugins)" = 0 ] && [ -z "$(box stuck)" ] \
  && ok "a stuck /reload-plugins/reload-plugins is cleared, then reloaded once" || bad "stuck: exit $rc: $out (sent $(sent stuck), box [$(box stuck)])"
own mine idle; poll idles mine || bad "mine never read idle"
typed mine '/reload-plugins and my note'
out=$(rs reload mine); rc=$?
[ "$rc" = 1 ] && grep -q '^mine: skipped.*a draft is in the prompt' <<<"$out" && [ "$(sent mine)" = 0 ] && [ "$(box mine)" = '/reload-plugins and my note' ] \
  && ok "a person's text that starts with /reload-plugins is left alone" || bad "mine: exit $rc: $out (box [$(box mine)])"
FAKE_DOUBLE=1 own dbl idle; poll idles dbl || bad "dbl never read idle"
out=$(rs reload dbl); rc=$?
[ "$rc" = 5 ] && grep -q '^dbl: unconfirmed.*cleared' <<<"$out" && [ "$(sent dbl)" = 0 ] && [ -z "$(box dbl)" ] \
  && ok "the paste doubled in the box: cleared, nothing sent, unconfirmed" || bad "dbl: exit $rc: $out (sent $(sent dbl), box [$(box dbl)])"

echo "== the typing lock: a stale one is taken over, a held one is waited for"
# lockdir <session>: where remote-session keeps that session's typing lock (the tmux server's socket and the session name)
lockdir() { local k; k=$(tmux display-message -p -t "=rs-$1:" '#{socket_path}')/rs-$1; k=${k//[^A-Za-z0-9._-]/_}; [ ${#k} -le 200 ] || k=${k: -200}; echo "$HOME/.local/state/remote-session/typing/$k"; }
# hold <session> <kind> [seconds old]: another remote-session's lock on it
hold() { local d; d=$(lockdir "$1"); mkdir -p "$d"; echo "$2 1 1" > "$d/owner"
  [ -z "${3:-}" ] || python3 -c 'import os, sys, time; t = time.time() - int(sys.argv[2]); os.utime(sys.argv[1], (t, t))' "$d" "$3"; }
own stale idle; poll idles stale || bad "stale never read idle"
hold stale reload 130
out=$(rs reload stale); rc=$?
[ "$rc" = 0 ] && grep -q '^stale: reloaded$' <<<"$out" && [ "$(sent stale)" = 1 ] && [ ! -e "$(lockdir stale)" ] \
  && ok "a lock 130s old is taken over, and released after" || bad "stale lock: exit $rc: $out (sent $(sent stale))"
own held idle; poll idles held || bad "held never read idle"
hold held reload
out=$(rs reload held); rc=$?
[ "$rc" = 1 ] && grep -q '^held: skipped (another remote-session is typing into it)$' <<<"$out" && [ "$(sent held)" = 0 ] && [ -e "$(lockdir held)" ] \
  && ok "another reload holds it: skipped, nothing typed, its lock left" || bad "held by a reload: exit $rc: $out (sent $(sent held))"
# a send holds it and does not let go: reload and send wait their 30s together, then say so and type nothing
hold held send
t0=$SECONDS
rs reload held > "$t/held-r" & a=$!
rs send held hello-h > "$t/held-s" & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?; took=$((SECONDS - t0))
[ "$ra" = 1 ] && grep -q '^held: skipped (another remote-session is typing into it)$' "$t/held-r" && [ "$rb" = 1 ] && grep -q 'held: skipped (another remote-session is typing into it)' "$t/held-s" \
  && [ "$(sent held)" = 0 ] && ! grep -q '^hello-h$' "$t/log-held" 2>/dev/null && [ "$took" -ge 29 ] && ok "a lock held 30s: reload and send both give up (1), typing nothing" || bad "held by a send: reload $ra [$(cat "$t/held-r")], send $rb [$(cat "$t/held-s")], ${took}s"
# once let go, the next caller types
rm -rf "$(lockdir held)"
out=$(rs reload held); rc=$?
[ "$rc" = 0 ] && [ "$(sent held)" = 1 ] && ok "a lock let go: the next reload types once" || bad "after release: $rc [$out] sent $(sent held)"

rs_summary
