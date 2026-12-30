#!/usr/bin/env bash
# integration-rc-real-path.sh: `rc <name> state|on|off` through the real path, with no paid session. The REAL client runs in local mode
# (REMOTE_SESSION_HOST=local), so client, host and the real state() all run, against a FAKE claude in a throwaway tmux server on its own
# socket. The fake draws the real captured screens (tests/fixtures-dialog/rc-*.screen, help.screen) and changes its screen on the keys rc
# sends: /rename <title> (takes it, shows the name, writes no event), /remote-control (a menu while Remote Control is on, "active" and on while it is off), Up (pointer), Enter (Disconnect), Escape
# (closes the menu). It reads keys with `read -rsn1`, tells Up (ESC [ A) from a lone Escape by a short wait after the ESC, and drops the
# bracketed-paste markers remote-session pastes with. It draws typed text in the prompt box. $t/onrename (draft, turn or dialog) is
# what happens right after a /rename, $t/drop a command whose Enter is lost once, $t/mute a /remote-control that leaves no state on screen. It writes SessionStart to the events file at launch and the test adds Stop once start has returned (start waits for SessionStart to be the last event), as the hooks would, so
# state() reads idle; a slash command fires no hook, so it writes none for those.
# Each case is its own check and reports on its own: a failure never stops the cases after it.
# The record (<name>.rc) comes from the real writers (a successful `rc on`, `rc off`, `stop`) wherever a case can; the one hand-written
# record is "record off, really on", which no real path leaves behind.
# Meant for a Linux host through a slot; it is skipped (exit 2) without tmux. Not for a Mac's own tmux server.
# The script under test is ../bin/remote-session, or $RS_BIN, or an older one built from git: RS_OLD_SHA=<sha> takes
# bin/remote-session (and its plugin.json) at that commit into a temp tree. What the paid live run still has to
# check is only what no fake can: the real menu's bytes.
# Usage: tests/integration-rc-real-path.sh   (RS_BIN=<path> or RS_OLD_SHA=<sha> to run an older script)
# shellcheck disable=SC2015  # "cond && ok || bad": ok only echoes and counts, so bad never runs after it
set -uo pipefail
unset TMUX
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "needs python3, which the start's trust check uses"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)
FX=$here/tests/fixtures-dialog
rs_tmpdir tmux
RS=${RS_BIN:-$here/bin/remote-session}
if [ -z "${RS_BIN:-}" ] && [ -n "${RS_OLD_SHA:-}" ]; then
  # an older script, as the commit had it, with the plugin.json beside it (--version reads it)
  mkdir -p "$t/old/bin" "$t/old/.claude-plugin"
  git -C "$here" show "$RS_OLD_SHA:bin/remote-session" > "$t/old/bin/remote-session" 2>/dev/null \
    || { echo "RS_OLD_SHA $RS_OLD_SHA: can't read bin/remote-session from git"; exit 2; }
  git -C "$here" show "$RS_OLD_SHA:.claude-plugin/plugin.json" > "$t/old/.claude-plugin/plugin.json" 2>/dev/null || true
  chmod +x "$t/old/bin/remote-session"; RS=$t/old/bin/remote-session
fi
[ -x "$RS" ] || { echo "no script to test at $RS"; exit 2; }
echo "script under test: $RS"
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET RS_EVENTS XDG_CONFIG_HOME
export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin" "$t/screens"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
st=$HOME/.local/state/remote-session

# the screens the fake draws: real captures, with runs of blank lines squeezed so a screen fits the 50-line pane. "plain" is the idle
# screen with the banner, the "active" line and the "disconnected" line all gone: nothing on it says whether Remote Control is on
S=$t/screens
cat -s "$FX/rc-on-2.1.328.screen" | grep -v 'focus-events' > "$S/banner.screen"
cat -s "$FX/rc-on-idle.screen" | grep -v '▝▝\|/remote-control is active\|Remote Control disconnected\|focus-events' > "$S/plain.screen"
cat -s "$FX/rc-disconnected-2.1.328.screen" > "$S/disc.screen"
cat -s "$FX/help.screen" > "$S/help.screen"
# the menu, pointer on each line (2 = Continue, 1 = Show QR code, 0 = Disconnect), with each footer Claude Code draws
cat -s "$FX/rc-menu-continue.screen" > "$S/menu-continue-2.screen"
cat -s "$FX/rc-menu-disconnect.screen" > "$S/menu-continue-0.screen"
sed 's/^   ❯ Continue/     Continue/; s/^     Show QR code/   ❯ Show QR code/' "$S/menu-continue-2.screen" > "$S/menu-continue-1.screen"
for i in 0 1 2; do sed 's/Esc to continue/Esc to close/' "$S/menu-continue-$i.screen" > "$S/menu-close-$i.screen"; done

# the pane's program must read as "claude" (see rs_claude_copy)
rs_claude_copy bashcopy "$t/real/claude"
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake-claude.sh"
export FAKE_DIR=$t
cat > "$t/fake-claude.sh" <<'EOS'
case "${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
# bash 3.2 (a Mac's /bin/bash) takes read -t in whole seconds only, and refuses 0.1 or 0.2 outright
T1=0.1 T2=0.2; [ "${BASH_VERSINFO[0]}" -ge 4 ] || T1=1 T2=1
D=$FAKE_DIR; on=0 view=plain idx=2 buf="" name="" drawn=""
draw() {
  local f footer=continue; [ -e "$D/footer" ] && read -r footer < "$D/footer"
  case $view in
    menu) f=menu-$footer-$idx ;;
    *) f=$view ;;
  esac
  printf '\033[2J\033[H'; [ -z "$name" ] || echo "renamed to $name"
  if [ -z "$buf" ]; then cat "$D/screens/$f.screen"
  else BUF=$buf awk '/^────────/ { a = b; b = NR } { l[NR] = $0 } END { for (i = 1; i <= NR; i++) print (i == a + 1 ? "❯ " ENVIRON["BUF"] : l[i]) }' "$D/screens/$f.screen"; fi
}
echo "$(date +%s) SessionStart" >> "$RS_EVENTS"
draw
while :; do
  if IFS= read -rsn1 -t "$T1" k; then
    case $k in
      $'\e')
        # a lone Escape, or the start of Up (ESC [ A) or a paste marker (ESC [ 200~ / ESC [ 201~)
        if IFS= read -rsn1 -t "$T2" k2 && [ "$k2" = "[" ]; then
          seq=""; while IFS= read -rsn1 -t "$T2" c; do seq+=$c; case $c in [A-Za-z~]) break ;; esac; done
          case $seq in A) if [ "$view" = menu ] && [ "$idx" -gt 0 ]; then idx=$((idx - 1)); draw; fi ;; esac   # 200~ and 201~: dropped
        elif [ "$view" = menu ]; then view=banner; draw; fi ;;
      ''|$'\r')
        if [ -s "$D/drop" ]; then
          read -r d < "$D/drop"
          case $buf in "$d"*) : > "$D/drop"; continue ;; esac
        fi
        cmd=$buf; buf="" drawn=""
        if [ "$view" = menu ]; then
          case $idx in 0) on=0; view=disc; draw ;; 2) view=banner; draw ;; esac
        else
          case $cmd in
            "/rename "*)
              name=${cmd#/rename }; after=""; [ ! -s "$D/onrename" ] || read -r after < "$D/onrename"
              case $after in
                draft) buf="half a message" drawn=1 ;;
                turn) echo "$(date +%s) UserPromptSubmit" >> "$RS_EVENTS" ;;
                dialog) view=help ;;
              esac
              draw ;;
            /remote-control*)
              echo "$cmd" >> "$D/seen"
              if [ -e "$D/mute" ]; then view=plain
              elif [ "$on" = 1 ]; then view=menu idx=2; else on=1; view=banner; fi
              draw ;;
            *) draw ;;
          esac
        fi ;;
      *) buf+=$k drawn="" ;;
    esac
  elif [ -n "$buf" ] && [ -z "$drawn" ]; then drawn=1; draw
  elif [ -s "$D/ctl" ]; then
    # the test's own way to put the fake in a state: "<on|off> <plain|banner|menu|help|disc>"
    read -r on view < "$D/ctl"; [ "$on" = on ] && on=1 || on=0; idx=2; buf="" name="" drawn=""
    draw; : > "$D/ctl"   # drawn first: setfake goes on as soon as the file is empty
  fi
done
EOS
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }
# setfake "<on|off> <view>": the fake draws that state; waits until it has taken it (a poll on the control file)
setfake() {
  echo "$1" > "$t/ctl"
  local i; for i in $(seq 1 100); do [ -s "$t/ctl" ] || return 0; sleep 0.1; done   # poll: the fake empties the file once it has drawn
  bad "the fake never took '$1'"
}
# want <label> <text> <code> <args to remote-session...>: exact text and exit code
want() {
  local label=$1 text=$2 code=$3; shift 3
  rs "$@"
  [ "$out" = "$text" ] && [ "$rc" = "$code" ] && ok "$label: $code, $text" || bad "$label: exit $rc: '$out' (wanted $code: '$text')"
}
seen() { [ -s "$t/seen" ] && wc -l < "$t/seen" | tr -d ' ' || echo 0; }
rec() { [ -f "$st/s.rc" ] && cat "$st/s.rc" || echo none; }

rs start s s --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || { bad "start: exit $rc: $out"; rs_summary; exit; }
# start waits for SessionStart as the last event; the turn's end, as the Stop hook logs it, comes after, so state() reads idle
echo "$(date +%s) Stop" >> "$st/s.events"

echo "== the menu is open (either footer): rc state, rc off, rc on"
for footer in continue close; do
  echo "$footer" > "$t/footer"; rm -f "$st/s.rc"; setfake "on menu"
  want "menu open ($footer footer): rc state" "on (menu open)" 0 rc s state
done
echo continue > "$t/footer"; rm -f "$st/s.rc"; : > "$t/seen"; setfake "on menu"
want "menu open: rc off" "Remote Control is off (its menu was open)" 0 rc s off
rs screen s
grep -q 'Remote Control disconnected' <<<"$out" && ! grep -q '[Ee]sc to' <<<"$out" && ok "menu open: the screen then shows the disconnected line and no menu" || bad "menu open: after rc off the screen is: $(grep -v '^[[:space:]]*$' <<<"$out" | tail -4 | tr '\n' '|')"
[ "$(rec)" = off ] && ok "menu open: the record is off" || bad "menu open: the record is $(rec)"
want "menu open: rc state afterwards" "off" 1 rc s state
rm -f "$st/s.rc"; setfake "on menu"
want "menu open: rc on" "Remote Control is already on (its menu was open; closed it)" 0 rc s on
rs screen s
! grep -q '[Ee]sc to' <<<"$out" && ok "menu open: rc on closed the menu" || bad "menu open: the menu is still open after rc on"

echo "== the banner has scrolled away and the record is on (a record written by rc on)"
rm -f "$st/s.rc"; setfake "off plain"
want "no banner, rc on (writes the record)" "Remote Control is on" 0 rc s on
[ "$(rec)" = on ] && ok "rc on wrote the record: on" || bad "rc on left the record $(rec)"
setfake "on plain"
want "no banner, record on: rc state" "on (last set by remote-session)" 0 rc s state
: > "$t/seen"
want "no banner, record on, really on: rc off" "Remote Control was on; it is off now" 0 rc s off
[ "$(rec)" = off ] && ok "rc off wrote the record: off" || bad "rc off left the record $(rec)"

echo "== the record says on, Remote Control is really off (switched off by hand since): bug 1"
rm -f "$st/s.rc"; setfake "off plain"
want "rc on (writes the record)" "Remote Control is on" 0 rc s on
setfake "off plain"   # the fake is off again, as after a hand switch; the record still says on
: > "$t/seen"
want "record on, really off: rc off" "Remote Control was off: switched on for a moment and back off" 0 rc s off
[ "$(seen)" = 2 ] && ok "record on, really off: exactly two /remote-control sent" || bad "record on, really off: $(seen) /remote-control sent"
want "record on, really off: it ends off" "off" 1 rc s state
[ "$(rec)" = off ] && ok "record on, really off: the record ends off" || bad "record on, really off: the record is $(rec)"

echo "== the record says off and Remote Control is really off: the toggle path"
setfake "off plain"; : > "$t/seen"
want "record off, really off: rc off" "Remote Control was off: switched on for a moment and back off" 0 rc s off
[ "$(seen)" = 2 ] && ok "record off, really off: exactly two /remote-control sent" || bad "record off, really off: $(seen) /remote-control sent"

echo "== the record says off and Remote Control is really on (the one hand-written record: no real path leaves it)"
printf 'off\n' > "$st/s.rc"; setfake "on plain"; : > "$t/seen"
want "record off, really on: rc off" "Remote Control was on; it is off now" 0 rc s off
[ "$(seen)" = 1 ] && ok "record off, really on: one /remote-control sent" || bad "record off, really on: $(seen) /remote-control sent"

echo "== no record and no banner"
rm -f "$st/s.rc"; setfake "off plain"
want "no record: rc state" "unknown" 2 rc s state

echo "== another dialog is open (/help): the gate bug 2 changed"
rm -f "$st/s.rc"; setfake "on help"; : > "$t/seen"
want "help open: rc off" "dialog" 9 rc s off
want "help open: rc on" "dialog" 9 rc s on
[ "$(seen)" = 0 ] && ok "help open: no /remote-control was sent" || bad "help open: $(seen) /remote-control sent"

echo "== rc on --title: /rename, then /remote-control with nothing after it"
locks() { find "$st/typing" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' '; }
submits() { grep -c ' UserPromptSubmit$' "$st/s.events" || true; }
rm -f "$st/s.rc"; setfake "off plain"; : > "$t/seen"; before=$(submits)
want "rc on --title" "Remote Control is on" 0 rc s on --title my-title
[ "$(cat "$t/seen")" = /remote-control ] && ok "/remote-control was sent bare, once" || bad "sent: $(cat "$t/seen")"
rs screen s
grep -q 'renamed to my-title' <<<"$out" && ok "the session has the name" || bad "no name on the screen"
[ "$(submits)" = "$before" ] && ok "no prompt event was added" || bad "prompt events: $before, now $(submits)"
[ "$(locks)" = 0 ] && ok "no typing lock is left" || bad "lock left: $(ls "$st/typing")"

echo "== something happens between the two commands: nothing more is typed"
for c in draft turn dialog; do
  rm -f "$st/s.rc"; setfake "off plain"; : > "$t/seen"; echo "$c" > "$t/onrename"
  rs rc s on --title my-title
  [ "$rc" = 5 ] && grep -q 'the name is set.*Remote Control was not switched on' <<<"$out" && ok "$c after /rename: 5, name set, not switched on" || bad "$c after /rename: exit $rc: $out"
  [ "$(seen)" = 0 ] && ok "$c: no /remote-control was sent" || bad "$c: $(seen) /remote-control sent"
  [ "$(locks)" = 0 ] && ok "$c: no typing lock is left" || bad "$c: lock left"
  : > "$t/onrename"; echo "$(date +%s) Stop" >> "$st/s.events"
done

echo "== a lost Enter, and a screen that never shows a state"
rm -f "$st/s.rc"; setfake "off plain"; : > "$t/seen"; echo "/rename" > "$t/drop"
rs rc s on --title my-title
[ "$rc" = 5 ] && grep -q 'Enter was lost' <<<"$out" && [ "$(seen)" = 0 ] && ok "/rename's Enter lost: 5, no /remote-control" || bad "/rename lost: exit $rc, $(seen) sent: $out"
[ "$(locks)" = 0 ] && ok "no typing lock is left" || bad "lock left"
setfake "off disc"; : > "$t/seen"; echo "/remote-control" > "$t/drop"
rs rc s on --title my-title
[ "$rc" = 5 ] && grep -q 'Enter was lost.*Remote Control is off' <<<"$out" && ok "/remote-control's Enter lost: 5, the screen reads off" || bad "/remote-control lost: exit $rc: $out"
[ "$(locks)" = 0 ] && ok "no typing lock is left" || bad "lock left"
rm -f "$st/s.rc"; setfake "off plain"; : > "$t/mute"
rs rc s on --title my-title
[ "$rc" = 5 ] && grep -q 'Remote Control is unknown' <<<"$out" && ! grep -q 'Remote Control is off' <<<"$out" && ok "no state on the screen: 5, unknown, never off" || bad "no state: exit $rc: $out"
[ "$(locks)" = 0 ] && ok "no typing lock is left" || bad "lock left"
rm -f "$t/mute"

echo "== stop removes the record (a record from a real rc on)"
setfake "on plain"
rs rc s on
[ "$(rec)" = on ] && ok "rc on wrote the record before stop" || bad "before stop the record is $(rec) (out: $out)"
rs stop s
[ "$rc" = 0 ] && [ "$(rec)" = none ] && ok "stop removed the record" || bad "stop: exit $rc: $out; record $(rec)"
# not covered: start --remote-control writing the record on: the fake would have to take the flag and its connect wait; the paid live run covers it

rs_summary
