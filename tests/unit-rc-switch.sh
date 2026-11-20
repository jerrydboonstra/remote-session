#!/usr/bin/env bash
# unit-rc-switch.sh: `rc <name> on|off [--title T]`, offline. The host-side functions (rc_state, rc_read, rc_menu_open, rc_selected, rc_switch and the
# readers under them) run here for real, in a fresh bash, with tmux, the session state, the paste and sleep faked as shell functions, so
# no tmux server or Claude session is used. The screens are the six in fixtures-dialog/rc-*.screen, captured from a real Claude Code
# (2.1.325) on a Linux host: the /remote-control menu with Continue selected and with Disconnect this session selected, the screen after
# Disconnect, after /remote-control switched it on, and the idle prompt on and off. The menu with Show QR code selected, between
# those two, is made from the Continue capture by moving the pointer. A scenario lists the screen each key press leads to.
# Two more screens are real captures from Claude Code 2.1.328 (rc-on-2.1.328.screen, rc-disconnected-2.1.328.screen, taken from a live run on a Linux
# host, the session link removed, the scratch folder and session names replaced by 'demo-dir-1' and 'demo-sess', every other byte kept): that Claude Code draws a no-break space after the '⎿' of the disconnected line.
# The caller's side (usage, the default title) is tests/integration-rc-caller.sh: it needs an ssh stand-in, which a unit test may not make.
# Usage: tests/unit-rc-switch.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
FX=$(cd "$(dirname "$0")" && pwd)/fixtures-dialog
rs_tmpdir
fns=$(for f in rc_state rc_read rc_menu_open rc_disconnected_line rc_selected rc_give_up rc_switch code draft_text input_text nodim dialog_open say fail; do
  awk -v f="$f" 'index($0, f "() {") == 1 { on = 1; print; if ($0 ~ /}[[:space:]]*$/ && $0 !~ /{[[:space:]]*$/) on = 0; next }
    on { print; if ($0 ~ /^}/) on = 0 }' "$RS"; done)
[ "$(grep -c '^[a-z_]*() {' <<<"$fns")" = 14 ] || { echo "couldn't read the functions from $RS"; exit 2; }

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

# run_rc <name> <want> <title> <session state>: runs rc_switch on the screens in $d. Files in $d: screen (the first), sent (the screen
# the paste leads to), up.1 up.2 (the screens the Up presses lead to), enter, escape. Prints the output, then "rc=<exit>", the text
# sent as "sent: <text>", and the keys as "keys: <k> <k>"
run_rc() { # <want> <title> <state>
  : > "$d/keys"; : > "$d/sent"; cp "$d/screen" "$d/now"
  out=$(bash -s <<EOF 2>&1
set -uo pipefail
S=rs-x; d=$d
$fns
pane() { cat "\$d/now"; }
state() { echo "$3"; }
sess() { :; }
sleep() { :; }
tm() { case \$1 in
  capture-pane) cat "\$d/now" ;;
  send-keys) k=\${@: -1}; echo "\$k" >> "\$d/keys"; n=\$(grep -c "^\$k\$" "\$d/keys"); f=\$d/\$(echo "\$k" | tr 'A-Z' 'a-z').\$n
    [ -f "\$f" ] || f=\$d/\$(echo "\$k" | tr 'A-Z' 'a-z'); [ -f "\$f" ] && cp "\$f" "\$d/now" ;;
  esac; }
paste_prompt() { printf '%s' "\$1" > "\$d/sent"; [ -f "\$d/after-send" ] && cp "\$d/after-send" "\$d/now"; COMMAND=1; }
rc_switch "$1" "$2"
EOF
  ); rc=$?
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

echo "== the screens say what state Remote Control is in"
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
rd_of() { # <screen> <session state>: output, then rc=<exit>; keys and text sent are logged in $t/rd.keys, which the caller empties once
  bash -s <<EOF 2>&1
set -uo pipefail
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
scn 1; cp "$FX/rc-menu-continue.screen" "$d/screen"; run_rc off T idle
check "off with the Remote Control menu already open (its footer is 'Esc to continue')" 9 "" "" dialog
scn 1; cp "$FX/help.screen" "$d/screen"; run_rc on T idle
check "on with a dialog open" 9 "" "" dialog
scn 1; cp "$t/menu-close.screen" "$d/screen"; run_rc off T idle
check "off with the 'Esc to close' menu already open" 9 "" "" dialog

echo "== the menu is read whichever footer it ends with"
for f in rc-menu-continue menu-close; do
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

echo "== 3: on sends /remote-control with the title, and a menu opening means it was already on"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/rc-connected.screen" "$d/after-send"
run_rc on my-title idle
check "on from off" 0 "/remote-control my-title" "" "Remote Control is on"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/rc-menu-continue.screen" "$d/after-send"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc on my-title idle
check "a menu opens instead: Escape only, 'already on'" 0 "/remote-control my-title" "Escape" "already on"
scn 3; cp "$t/no-state.screen" "$d/screen"
cp "$FX/rc-menu-continue.screen" "$d/after-send"; cp "$FX/rc-on-idle.screen" "$d/escape"
run_rc on my-title idle
check "on with the state unreadable still goes ahead; a menu means already on" 0 "/remote-control my-title" "Escape" "already on"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; sed 's/^\( ▝▝   ▝▝   .*\) · \/rc$/\1 · \/rc connecting…/; s/^\(.*▝▝   ▝▝   [^ ]*\)$/\1 · \/rc connecting…/' "$FX/rc-connected.screen" > "$d/after-send"
run_rc on my-title idle
check "the banner still says connecting: not reported on" 5 "/remote-control my-title" "" "neither Remote Control on nor its menu"
scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; { cat "$FX/rc-off-idle.screen"; echo '  /rc failed'; } > "$d/after-send"
run_rc on my-title idle
check "token auth: the screen says '/rc failed'" 5 "/remote-control my-title" "" "/rc failed"

scn 3; cp "$FX/rc-off-idle.screen" "$d/screen"; cp "$FX/help.screen" "$d/after-send"; cp "$FX/rc-off-idle.screen" "$d/escape"
run_rc on my-title idle
check "on gives up with a dialog open: Escape once, said so" 5 "/remote-control my-title" "Escape" "pressed Escape"

echo "== 4: already in the asked state, nothing is sent; an unreadable state refuses off"
scn 4; cp "$FX/rc-on-idle.screen" "$d/screen"; run_rc on T idle
check "on, already on" 0 "" "" "already on"
scn 4; cp "$FX/rc-off-idle.screen" "$d/screen"; run_rc off T idle
check "off, already off" 0 "" "" "already off"
scn 4; cp "$t/no-state.screen" "$d/screen"; run_rc off T idle
check "off with the state unreadable" 5 "" "" "can't tell from the screen"

rs_summary
