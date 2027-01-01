#!/usr/bin/env bash
# unit-rc-switch.sh: `rc <name> on|off [--title T]`, offline. The host-side functions (rc_state, rc_read, rc_menu_open, rc_selected, rc_switch and the
# readers under them) run here for real, in a fresh bash, with tmux, the session state, the paste and sleep faked as shell functions, so
# no tmux server or Claude session is used. The screens are the six in fixtures-dialog/rc-*.screen, captured from a real Claude Code
# (2.1.325) on a Linux host: the /remote-control menu with Continue selected and with Disconnect this session selected, the screen after
# Disconnect, after /remote-control switched it on, and the idle prompt on and off. The menu with Show QR code selected, between
# those two, is made from the Continue capture by moving the pointer. A scenario lists the screen each key press leads to.
# Two more screens are real captures from Claude Code 2.1.328 (rc-on-2.1.328.screen, rc-disconnected-2.1.328.screen, taken from a live run on a Linux
# host, the session link removed, the scratch folder and session names replaced by 'demo-dir-1' and 'demo-sess', every other byte kept): that Claude Code draws a no-break space after the '⎿' of the disconnected line.
# The state word each run_rc case passes (idle, dialog) is typed by hand here. tests/integration-rc-real-path.sh proves it is what the real state() says on that screen, in a fake claude: the open menu reads dialog (its "menu open" cases), the idle screens read idle (its "banner scrolled away", "record" and "no record" cases), /help reads dialog (its "help open" case). A drift fails that test, not this one.
# The caller's side (usage, the title it sends) is tests/integration-rc-caller.sh: it needs an ssh stand-in, which a unit test may not make.
# Usage: tests/unit-rc-switch.sh
# shellcheck disable=SC2015  # "cond && ok || bad": ok only echoes and counts, so bad never runs after it
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib/host-body.sh"
RS=${RS_BIN:-$ROOT/bin/remote-session}   # RS_BIN: an older script to run the same checks on (default: this tree's)
# the host functions: this tree's lib/host-*.sh, or the here-document of the older single-file script RS_BIN names
if [ -n "${RS_BIN:-}" ]; then htext=$(sed -n "/^read -r -d '' REMOTE <<'EOF'/,/^EOF\$/p" "$RS" | sed '1d;$d'); else htext=$(rs_host_text "$ROOT"); fi
FX=$(cd "$(dirname "$0")" && pwd)/fixtures-dialog
rs_tmpdir
lift() { awk -v f="$1" 'index($0, f "() {") == 1 { on = 1; print; if ($0 ~ /}[[:space:]]*$/ && $0 !~ /{[[:space:]]*$/) on = 0; next }
    on { print; if ($0 ~ /^}/) on = 0 }' <<<"$htext"; }
fns=$(for f in rc_state rc_record_set rc_record_get rc_resolve rc_read pane_footer rc_menu_open rc_disconnected_line rc_selected rc_give_up rc_disconnect rc_close_menu rc_switch code draft_text input_text nodim dialog_open limit_wait idle_or_dialog say fail; do
  lift "$f"; done)
[ "$(grep -c '^[a-z_]*() {' <<<"$fns")" = 22 ] || { echo "couldn't read the functions from ${RS_BIN:-$ROOT/lib}"; exit 2; }
# rc on's own helpers, apart from the count: a script from before them has none
fns+=$'\n'$(lift rc_seen; lift rc_ready)

# the screens that are not captures: made from a capture, said so here
sed 's/^   ❯ Disconnect this session/     Disconnect this session/; s/^     Show QR code/   ❯ Show QR code/' "$FX/rc-menu-disconnect.screen" > "$t/menu-qr.screen"
sed 's/^   ❯ Continue/     Continue/; s/^     Show QR code/   ❯ Show QR code/' "$FX/rc-menu-continue.screen" > "$t/menu-qr2.screen"
# the menu as Claude Code 2.1.327 draws it: the same lines, its footer "Esc to close" (not a capture: a sed of rc-menu-*.screen)
sed 's/Esc to continue/Esc to close/' "$FX/rc-menu-continue.screen" > "$t/menu-close.screen"
sed 's/Esc to continue/Esc to close/' "$FX/rc-menu-disconnect.screen" > "$t/menu-close-disc.screen"
sed 's/^   ❯ Continue/     Continue/; s/^     Show QR code/   ❯ Show QR code/' "$t/menu-close.screen" > "$t/menu-close-qr.screen"
# the on screen with its banner scrolled away, and one with text typed in the prompt box
grep -v '▝▝' "$FX/rc-on-idle.screen" > "$t/on-no-banner.screen"
grep -vE 'Remote Control disconnected|remote-control is active' "$t/on-no-banner.screen" > "$t/no-state.screen"
# text typed in the box: the line under the last but one border (Claude pads the empty prompt with a no-break space)
awk '/^────────/ { a = b; b = NR } { l[NR] = $0 } END { for (i = 1; i <= NR; i++) print (i == a + 1 ? "❯ half a message" : l[i]) }' "$FX/rc-on-idle.screen" > "$t/typed.screen"

# run_rc <want> <title> <session state>: runs rc_switch on the screens in $d. Files in $d: screen (the first), sent (the screen
# the paste leads to; after-rename for a /rename paste, which otherwise leaves the screen alone), up.1 up.2 (the screens the Up presses lead to), enter, escape. Prints the output, then "rc=<exit>", the text
# sent one line per paste, the keys on one line. $d/trace is the order of
# lock, look (state), paste and unlock. Files state.after (the state once /rename is in), queued (the /rename paste is queued), nolock
# (the lock can't be had after /rename) and fail (the /remote-control paste fails with that reason) make the rare cases
run_rc() { # <want> <title> <state>
  rm -f "$d/sends" "$d/held" "$d/renamed"; : > "$d/keys"; : > "$d/sent"; : > "$d/trace"; cp "$d/screen" "$d/now"
  out=$(bash -s <<EOF 2>&1
set -uo pipefail
S=rs-x; d=$d; RCREC=$d/rec
$fns
pane() { cat "\$d/now"; }
state() { echo look >> "\$d/trace"; if [ -f "\$d/renamed" ] && [ -f "\$d/state.after" ]; then cat "\$d/state.after"; else echo "$3"; fi; }
sess() { :; }
start_left() { :; }
sleep() { :; }
# the lock is a file, so a release inside a subshell shows to the caller, as the real one's folder does; released at exit, as the real trap does
type_lock() { [ ! -e "\$d/held" ] || return 0; [ ! -e "\$d/renamed" ] || [ ! -e "\$d/nolock" ] || return 1; : > "\$d/held"; echo lock >> "\$d/trace"; trap type_unlock EXIT; }
type_unlock() { [ -e "\$d/held" ] || return 0; rm -f "\$d/held"; echo unlock >> "\$d/trace"; trap - EXIT; }
tm() { case \$1 in
  (capture-pane) cat "\$d/now" ;;
  (send-keys) k=\${@: -1}; echo "\$k" >> "\$d/keys"; n=\$(grep -c "^\$k\$" "\$d/keys"); f=\$d/\$(echo "\$k" | tr 'A-Z' 'a-z').\$n
    [ -f "\$f" ] || f=\$d/\$(echo "\$k" | tr 'A-Z' 'a-z'); [ -f "\$f" ] && cp "\$f" "\$d/now" ;;
  esac; }
paste_prompt() { type_lock send; printf '%s\\n' "\$1" >> "\$d/sent"; echo "paste \$1" >> "\$d/trace"; COMMAND=1
  case \$1 in
  (/rename*) [ ! -e "\$d/failrename" ] || fail "tmux couldn't paste the text"; : > "\$d/renamed"; [ ! -f "\$d/after-rename" ] || cp "\$d/after-rename" "\$d/now"; [ ! -e "\$d/queued" ] || QUEUED=1 ;;
  (*) echo x >> "\$d/sends"; n=\$(wc -l < "\$d/sends" | tr -d " ")
    [ ! -e "\$d/fail" ] || fail "\$(cat "\$d/fail")"
    if [ -f "\$d/tstate" ]; then
      # a fake /remote-control that toggles: off -> on prints the active line; on -> opens the menu
      if [ "\$(cat "\$d/tstate")" = off ]; then echo on > "\$d/tstate"; cp "\$d/t-active" "\$d/now"; else cp "\$d/t-menu" "\$d/now"; fi
    elif [ -f "\$d/send.\$n" ]; then cp "\$d/send.\$n" "\$d/now"
    elif [ -f "\$d/after-send" ]; then cp "\$d/after-send" "\$d/now"; fi ;;
  esac
  type_unlock; }
rc_switch "$1" "$2"
EOF
  ); rc=$?
  recd=$(cat "$d/rec" 2>/dev/null || true)
  keys=$(tr '\n' ' ' < "$d/keys" | sed 's/ $//')
}
scn() { d=$t/scn.$1; rm -rf "$d"; mkdir -p "$d"; }
show() { printf '%s' "${out//$'\n'/ | }"; }
check() { # <what> <want exit> <want sent> <want keys> [text the output has]
  local ok=1 why=""
  [ "$rc" = "$2" ] || { ok=""; why+=" exit $rc, want $2;"; }
  [ "$(cat "$d/sent")" = "$3" ] || { ok=""; why+=" sent '$(cat "$d/sent")', want '$3';"; }
  [ "$keys" = "$4" ] || { ok=""; why+=" keys '$keys', want '$4';"; }
  [ -z "${5:-}" ] || grep -qF -- "$5" <<<"$out" || { ok=""; why+=" output lacks '$5';"; }
  [ -n "$ok" ] && ok "$1 (exit $rc, sent '$(cat "$d/sent")', keys '$keys')" || bad "$1:$why output: $(show)"
}

twice=$'/remote-control\n/remote-control'
named=$'/rename my-title\n/remote-control'
echo "== the screens say what state Remote Control is in"
# the state word passed to rd_of (idle) is by hand: integration-rc-real-path.sh, "banner has scrolled away" and "no record", shows the real state() says idle on these screens
rs_of() { bash -s <<EOF
set -uo pipefail
$fns
pane() { cat "$1"; }
rc_state
EOF
}
for pair in rc-on-2.1.328:on rc-disconnected-2.1.328:off rc-on-idle:on rc-connected:on rc-off-idle:off rc-disconnected:off rc-menu-continue:on rc-menu-disconnect:on; do
  s=${pair%%:*}; want=${pair##*:}; got=$(rs_of "$FX/$s.screen")
  [ "$got" = "$want" ] && ok "$s reads $want" || bad "$s reads '$got', want $want"
done
got=$(rs_of "$t/on-no-banner.screen"); [ "$got" = on ] && ok "the banner scrolled away, the later 'active' line still reads on" || bad "no banner: '$got'"
printf '  ⎿  not a line of its own\n❯ Remote Control disconnected. (quoted in a reply)\n' > "$t/quoted.screen"
got=$(rs_of "$t/quoted.screen"); [ "$got" = unknown ] && ok "the words quoted in a reply are not a state (unknown)" || bad "quoted: '$got'"
got=$(rs_of "$FX/help.screen"); [ "$got" = off ] && ok "the /help screen's banner shows no /rc: off" || bad "help screen: '$got'"
got=$(rs_of "$t/no-state.screen"); [ "$got" = unknown ] && ok "no banner and no active or disconnected line reads unknown" || bad "no-state: '$got'"

echo "== rc <name> state: rc_read prints the state word and exits 0, 1 or 2; a missing session is missing, exit 4; it sends nothing"
rd_of() { # <screen> <session state> [record]: output, then rc=<exit>; keys and text sent are logged in $t/rd.keys, which the caller empties once
  bash -s <<EOF 2>&1
set -uo pipefail
RCREC=$t/rd.rc; rm -f "\$RCREC"; [ -z "${3:-}" ] || echo "${3:-}" > "\$RCREC"
$fns
pane() { cat "$1"; }
state() { echo "$2"; }
tm() { echo "\$*" >> "$t/rd.keys"; }
paste_prompt() { echo paste >> "$t/rd.keys"; }
rc_read; echo "rc=\$?"
EOF
}
: > "$t/rd.keys"
for row in rc-on-idle:idle:on:0 rc-off-idle:idle:off:1 rc-disconnected:idle:off:1 rc-on-idle:busy:on:0 rc-off-idle:permission:off:1; do
  IFS=: read -r s st w c <<<"$row"; got=$(rd_of "$FX/$s.screen" "$st" | tr '\n' ' ')
  [ "$got" = "$w rc=$c " ] && ok "state on $s ($st session) prints $w and exits $c" || bad "state on $s ($st session): '$got', want '$w rc=$c '"
done
got=$(rd_of "$t/no-state.screen" idle | tr '\n' ' '); [ "$got" = "unknown rc=2 " ] && ok "state with no readable banner prints unknown and exits 2" || bad "no banner: '$got'"
got=$(rd_of "$FX/rc-on-idle.screen" missing | tr '\n' ' '); [ "$got" = "missing rc=4 " ] && ok "state on a session that isn't running prints missing and exits 4" || bad "missing: '$got'"
[ ! -s "$t/rd.keys" ] && ok "state sent no key and no text, in any case" || bad "state sent: $(cat "$t/rd.keys")"

echo "== 1: a session that isn't idle gets idle's code for its state, and no keys"
for st in busy:1 permission:2 exited:3 missing:4 limit:7; do
  scn 1; cp "$FX/rc-on-idle.screen" "$d/screen"; run_rc off T "${st%%:*}"
  check "off on a ${st%%:*} session" "${st##*:}" "" "" "${st%%:*}"
done
scn 1; cp "$t/typed.screen" "$d/screen"; run_rc off T idle
check "off with text typed in the box" 6 "" "" typed
# an open Remote Control menu is acted on, not refused (cases in "5" below); any other dialog still answers dialog
scn 1; cp "$FX/help.screen" "$d/screen"; run_rc on T idle
check "on with a dialog open" 9 "" "" dialog

echo "== the menu is read whichever footer it ends with"
for f in rc-menu-continue menu-close rc-menu-2.1.346; do
  src=$FX/$f.screen; [ -f "$src" ] || src=$t/$f.screen
  got=$(bash -s <<EOF2
set -uo pipefail
$fns
pane() { cat "$src"; }
rc_menu_open && echo open || echo closed
EOF2
)
  [ "$got" = open ] && ok "rc_menu_open is true on $f" || bad "rc_menu_open on $f: $got"
done

echo "== 2: off picks Disconnect this session by its text, wherever the pointer starts"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/rc-menu-continue.screen" "$d/after-send"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "pointer on Continue: Up, Up, Enter" 0 "/remote-control" "Up Up Enter" "Remote Control is off"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/rc-menu-disconnect.screen" "$d/after-send"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "pointer already on Disconnect this session: Enter only" 0 "/remote-control" "Enter" "Remote Control is off"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$t/menu-qr.screen" "$d/after-send"
cp "$FX/rc-menu-disconnect.screen" "$d/up.1"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "pointer on Show QR code: Up, Enter" 0 "/remote-control" "Up Enter" "Remote Control is off"
echo "== 2: and it succeeds only when the screen says disconnected"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/rc-menu-disconnect.screen" "$d/after-send"; cp "$FX/rc-on-idle.screen" "$d/enter"
run_rc off T idle
check "Enter pressed but the screen never shows the disconnected line" 5 "/remote-control" "Enter" "never showed 'Remote Control disconnected.'"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$t/menu-close-disc.screen" "$d/after-send"; cp "$t/menu-close-disc.screen" "$d/enter"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc off T idle
check "Enter pressed and the menu is still open: Escape once, said so" 5 "/remote-control" "Enter Escape" "pressed Escape"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/rc-menu-continue.screen" "$d/after-send"
run_rc off T idle
check "a pointer that never reaches Disconnect: Escape, nothing selected" 5 "/remote-control" "Up Up Up Up Escape" "couldn't move the menu's pointer"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/help.screen" "$d/after-send"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc off T idle
check "the menu never opens but a dialog is open: Escape once, and the message says so" 5 "/remote-control" "Escape" "pressed Escape"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/help.screen" "$d/after-send"
run_rc off T idle
check "the dialog stays open after Escape: said so" 5 "/remote-control" "Escape" "still open"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$FX/rc-on-idle.screen" "$d/after-send"
run_rc off T idle
check "the menu never opens and nothing is open: no Escape" 5 "/remote-control" "" "menu didn't open"
echo "== 2: the menu with the footer 'Esc to close' (2.1.327)"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$t/menu-close.screen" "$d/after-send"
cp "$t/menu-close-qr.screen" "$d/up.1"; cp "$t/menu-close-disc.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "off on the 'Esc to close' menu: Up, Up, Enter" 0 "/remote-control" "Up Up Enter" "Remote Control is off"
scn 2; cp "$FX/rc-on-idle.screen" "$d/screen"; cp "$t/menu-close.screen" "$d/after-send"
run_rc off T idle
check "pointer never moves on the 'Esc to close' menu: Escape, said so" 5 "/remote-control" "Up Up Up Up Escape" "pressed Escape"

echo "== 2: Claude Code 2.1.328's real screens (fixtures rc-*-2.1.328.screen: captures with a no-break space after the '⎿' and the session link removed)"
scn 2; cp "$FX/rc-on-2.1.328.screen" "$d/screen"; cp "$t/menu-close-disc.screen" "$d/after-send"; cp "$FX/rc-disconnected-2.1.328.screen" "$d/enter"
run_rc off T idle
check "off ends on the real 2.1.328 disconnected screen" 0 "/remote-control" "Enter" "Remote Control is off"

echo "== 3: on names the session with /rename, then sends /remote-control bare; a menu opening means it was already on"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/rc-connected.screen" "$d/after-send"
run_rc on my-title idle
check "on from off" 0 "$named" "" "Remote Control is on"
[ "$(tr '\n' '|' < "$d/trace")" = "lock|look|paste /rename my-title|unlock|lock|look|paste /remote-control|unlock|" ] \
  && ok "the second look and the /remote-control paste run under one hold of the lock" || bad "trace: $(tr '\n' '|' < "$d/trace")"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/rc-connected.screen" "$d/after-send"
run_rc on "" idle
check "on with no title: /remote-control only" 0 "/remote-control" "" "Remote Control is on"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/rc-menu-continue.screen" "$d/after-send"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc on my-title idle
check "a menu opens instead: Escape only, 'already on'" 0 "$named" "Escape" "already on"
scn 3; cp "$t/no-state.screen" "$d/screen"
cp "$FX/rc-menu-continue.screen" "$d/after-send"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc on my-title idle
check "on with the state unreadable still goes ahead; a menu means already on" 0 "$named" "Escape" "already on"
scn 3; cp "$t/no-state.screen" "$d/screen"; cp "$FX/rc-menu-continue.screen" "$d/after-send"
run_rc on my-title idle
check "that menu stays open after Escape: exit 5, and it says on" 5 "$named" "Escape" "Remote Control is on"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; sed 's/^\( ▝▝   ▝▝   .*\) · \/rc$/\1 · \/rc connecting…/; s/^\(.*▝▝   ▝▝   [^ ]*\)$/\1 · \/rc connecting…/' "$FX/rc-connected.screen" > "$d/after-send"
run_rc on my-title idle
check "the banner still says connecting: not reported on" 5 "$named" "" "neither Remote Control on nor its menu"
grep -qF 'Remote Control is still connecting' <<<"$out" && ok "and it says still connecting" || bad "connecting: $(show)"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; { cat "$FX/rc-off-idle.screen"; echo '  /rc failed'; } > "$d/after-send"
run_rc on my-title idle
check "token auth: the screen says '/rc failed'" 5 "$named" "" "/rc failed"
grep -qF 'Remote Control is off' <<<"$out" && ok "and it says what the screen reads: off" || bad "/rc failed: $(show)"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/help.screen" "$d/after-send"; cp "$FX/rc-off-idle.screen" "$d/escape"
run_rc on my-title idle
check "on gives up with a dialog open: Escape once, said so" 5 "$named" "Escape" "pressed Escape"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; echo "sent, but the Enter was lost" > "$d/fail"
run_rc on my-title idle
check "the /remote-control paste fails: exit 5 with its reason" 5 "$named" "" "the Enter was lost"
grep -qF 'Remote Control is off' <<<"$out" && grep -qF 'the name is set' <<<"$out" && ok "and it says the name is set and the screen reads off" || bad "paste failed: $(show)"
[ ! -e "$d/held" ] && ok "no lock is left" || bad "the lock is still held"

scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; : > "$d/failrename"
run_rc on my-title idle
check "/rename can't be typed: no /remote-control" 5 "/rename my-title" "" "couldn't paste"
[ ! -e "$d/held" ] && ok "no lock is left" || bad "the lock is still held"
scn 3; cp "$t/no-state.screen" "$d/screen"; echo off > "$d/rec"; echo "sent, but the Enter was lost" > "$d/fail"
run_rc on my-title idle
check "a failure with a record saying off and no screen line: unknown, never off" 5 "$named" "" "Remote Control is unknown"

echo "== 3: after /rename it looks again, and types nothing more unless the session is idle with an empty box"
for c in draft turn dialog nolock queued; do
  scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"
  case $c in
    draft) cp "$t/typed.screen" "$d/after-rename" ;;
    turn) echo busy > "$d/state.after" ;;
    dialog) cp "$FX/help.screen" "$d/after-rename" ;;
    *) : > "$d/$c" ;;
  esac
  run_rc on my-title idle
  check "$c after /rename: only /rename was sent" 5 "/rename my-title" "" "Remote Control was not switched on"
  [ ! -e "$d/held" ] && ok "$c: no lock is left" || bad "$c: the lock is still held"
done
grep -qF 'queued' <<<"$out" && ok "a queued /rename is called queued, not set" || bad "queued: $(show)"

echo "== 5: an already-open menu proves on: off disconnects from it, on closes it"
# state "dialog" below is by hand: integration-rc-real-path.sh, "the menu is open", shows the real state() gives dialog on this menu (both footers); "help open" shows it for /help
scn 5; cp "$FX/rc-menu-continue.screen" "$d/screen"; cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T dialog
check "off with the 'Esc to continue' menu open: Up, Up, Enter, nothing sent" 0 "" "Up Up Enter" "Remote Control is off"
[ "$recd" = off ] && ok "the record says off after it" || bad "record after menu off: '$recd'"
scn 5; cp "$t/menu-close.screen" "$d/screen"; cp "$t/menu-close-qr.screen" "$d/up.1"; cp "$t/menu-close-disc.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T dialog
check "off with the 'Esc to close' menu open: Up, Up, Enter" 0 "" "Up Up Enter" "Remote Control is off"
scn 5; cp "$FX/rc-menu-disconnect.screen" "$d/screen"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T dialog
check "off with the menu open on Disconnect: Enter only" 0 "" "Enter" "Remote Control is off"
scn 5; cp "$FX/rc-menu-continue.screen" "$d/screen"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc on T dialog
check "on with the menu open: Escape only, already on" 0 "" "Escape" "already on"
scn 5; cp "$FX/rc-menu-continue.screen" "$d/screen"
run_rc on T dialog
check "on with the menu open that Escape can't close: refused, exit 5" 5 "" "Escape" "still open"
scn 5; cp "$FX/help.screen" "$d/screen"; run_rc off T dialog
check "off with another dialog open still answers dialog" 9 "" "" dialog
scn 5; cp "$FX/rc-menu-continue.screen" "$d/screen"; echo off > "$d/rec"; cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T dialog
check "a menu beats a record that says off" 0 "" "Up Up Enter" "Remote Control is off"

echo "== 6: the record of the last switch, when no screen line tells (Done when 2)"
scn 6; cp "$t/no-state.screen" "$d/screen"; echo on > "$d/rec"; cp "$FX/rc-menu-continue.screen" "$d/after-send"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "record on, no state line: off disconnects" 0 "/remote-control" "Up Up Enter" "was on"
scn 6; cp "$t/no-state.screen" "$d/screen"; echo off > "$d/rec"; echo off > "$d/tstate"; cp "$FX/rc-connected.screen" "$d/t-active"; cp "$FX/rc-menu-continue.screen" "$d/t-menu"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "record off, no state line: off never trusts it; asks /remote-control, ends off (it was off)" 0 "$twice" "Up Up Enter" "was off"
scn 6; cp "$t/no-state.screen" "$d/screen"; echo off > "$d/rec"; cp "$FX/rc-connected.screen" "$d/after-send"
run_rc on T idle
check "record off, no state line: on switches it on and records on" 0 $'/rename T\n/remote-control' "" "Remote Control is on"
[ "$recd" = on ] && ok "the record says on after it" || bad "record after on: '$recd'"
scn 6; cp "$FX/rc-off-idle.screen" "$d/screen"; echo on > "$d/rec"
run_rc off T idle
check "a screen line that says off beats a record that says on" 0 "" "" "already off"

echo "== 7: no screen line and no record: off asks /remote-control (Done when 3)"
scn 7; cp "$t/no-state.screen" "$d/screen"; cp "$FX/rc-menu-continue.screen" "$d/after-send"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "the menu opens: it was on, Disconnect from it" 0 "/remote-control" "Up Up Enter" "was on"
scn 7; cp "$t/no-state.screen" "$d/screen"; cp "$FX/rc-connected.screen" "$d/after-send"; cp "$FX/rc-menu-continue.screen" "$d/send.2"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "the screen says active: it was off; /remote-control again, then Disconnect" 0 "$twice" "Up Up Enter" "was off: switched on for a moment and back off"
[ "$recd" = off ] && ok "the record says off after it" || bad "record after was-off: '$recd'"
scn 7; cp "$t/no-state.screen" "$d/screen"
run_rc off T idle
check "neither the menu nor the active line: gives up, nothing else sent" 5 "/remote-control" "" "neither its menu nor Remote Control on"

echo "== 7: the same with a fake /remote-control that toggles, as the real one does"
scn 7; cp "$t/no-state.screen" "$d/screen"; echo off > "$d/tstate"; cp "$FX/rc-connected.screen" "$d/t-active"; cp "$FX/rc-menu-continue.screen" "$d/t-menu"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "a session that is off ends off after two /remote-control, and says was off" 0 "$twice" "Up Up Enter" "was off"
[ "$(wc -l < "$d/sends" | tr -d " ")" = 2 ] && ok "exactly two /remote-control were sent" || bad "sends: $(wc -l < "$d/sends")"
scn 7; cp "$t/no-state.screen" "$d/screen"; echo on > "$d/tstate"; cp "$FX/rc-connected.screen" "$d/t-active"; cp "$FX/rc-menu-continue.screen" "$d/t-menu"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "a session that is on ends off after one /remote-control, and says was on" 0 "/remote-control" "Up Up Enter" "was on"
[ "$(wc -l < "$d/sends" | tr -d " ")" = 1 ] && ok "exactly one /remote-control was sent" || bad "sends: $(wc -l < "$d/sends")"

echo "== 7: a stale record that says on while it is off (switched off by hand): rc off ends off, never leaves it on"
scn 7; cp "$t/no-state.screen" "$d/screen"; echo on > "$d/rec"; echo off > "$d/tstate"; cp "$FX/rc-connected.screen" "$d/t-active"; cp "$FX/rc-menu-continue.screen" "$d/t-menu"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "record on but it is off: switched on for a moment and back off" 0 "$twice" "Up Up Enter" "was off: switched on for a moment and back off"
[ "$recd" = off ] && [ "$(cat "$d/tstate")" = on ] && ok "the record is corrected to off" || bad "record '$recd'"
scn 7; cp "$t/no-state.screen" "$d/screen"; echo on > "$d/rec"; echo on > "$d/tstate"; cp "$FX/rc-connected.screen" "$d/t-active"; cp "$FX/rc-menu-continue.screen" "$d/t-menu"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "record on and it is on: one /remote-control, disconnect" 0 "/remote-control" "Up Up Enter" "was on"

echo "== 7: a record that says off while it is really on (switched on by hand, line scrolled away): rc off still ends off (Done when 5)"
scn 7; cp "$t/no-state.screen" "$d/screen"; echo off > "$d/rec"; echo on > "$d/tstate"; cp "$FX/rc-connected.screen" "$d/t-active"; cp "$FX/rc-menu-continue.screen" "$d/t-menu"
cp "$t/menu-qr2.screen" "$d/up.1"; cp "$FX/rc-menu-disconnect.screen" "$d/up.2"; cp "$FX/rc-disconnected.screen" "$d/enter"
run_rc off T idle
check "record off but it is on: asks /remote-control, disconnects, says was on" 0 "/remote-control" "Up Up Enter" "was on"
[ "$(wc -l < "$d/sends" | tr -d " ")" = 1 ] && ok "exactly one /remote-control was sent" || bad "sends: $(wc -l < "$d/sends")"

echo "== rc state reads the menu and the record, saying which (stdout after the word; codes unchanged)"
got=$(rd_of "$FX/rc-menu-continue.screen" idle | tr '\n' ' '); [ "$got" = "on (menu open) rc=0 " ] && ok "the menu screen (banner and all): on (menu open)" || bad "menu with banner: '$got'"
grep -v '▝▝' "$FX/rc-menu-continue.screen" > "$t/menu-nobanner.screen"
got=$(rd_of "$t/menu-nobanner.screen" idle off | tr '\n' ' '); [ "$got" = "on (menu open) rc=0 " ] && ok "menu open (no banner), even with a record saying off: on (menu open)" || bad "menu: '$got'"
got=$(rd_of "$t/no-state.screen" idle on | tr '\n' ' '); [ "$got" = "on (last set by remote-session) rc=0 " ] && ok "record on: on (last set by remote-session), exit 0" || bad "record on: '$got'"
got=$(rd_of "$t/no-state.screen" idle off | tr '\n' ' '); [ "$got" = "off (last set by remote-session) rc=1 " ] && ok "record off: off (last set by remote-session), exit 1" || bad "record off: '$got'"
got=$(rd_of "$t/no-state.screen" idle junk | tr '\n' ' '); [ "$got" = "unknown rc=2 " ] && ok "a record holding anything else is no record: unknown, exit 2" || bad "junk record: '$got'"
got=$(rd_of "$FX/rc-off-idle.screen" idle on | tr '\n' ' '); [ "$got" = "off rc=1 " ] && ok "a screen line wins over the record: off, no note" || bad "screen over record: '$got'"

echo "== 4: already in the asked state, nothing is sent; an unreadable state refuses off"
scn 4; cp "$FX/rc-on-idle.screen" "$d/screen"; run_rc on T idle
check "on, already on" 0 "" "" "already on"
scn 4; cp "$FX/rc-off-idle.screen" "$d/screen"; run_rc off T idle
check "off, already off" 0 "" "" "already off"

echo "== the stub is tied to the real code: what state() ends in for the open menu"
# state()'s Stop, SessionStart and Interrupted arms end in idle_or_dialog; the menu cases above stub state as dialog because this prints it
real=$(bash -s <<EOF 2>&1
set -uo pipefail
$fns
pane() { cat "$FX/rc-menu-continue.screen"; }
idle_or_dialog
EOF
)
check_eq() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', want '$3'"; }
check_eq "the real idle_or_dialog says dialog on the Remote Control menu (the state the menu cases stub)" "$real" dialog

rs_summary
