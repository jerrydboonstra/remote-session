#!/usr/bin/env bash
# Offline check of the dialog state: `state` says "dialog" (code 9) when Claude Code has a dialog open (/help, a menu, an
# AskUserQuestion prompt), wherever it would have said "idle", and a dialog is read only where Claude Code draws one: it
# replaces the prompt box and ends the pane with its "Esc to cancel" line, so the words higher up, in the transcript, never
# count. The four screens in fixtures-dialog/ were captured from a real Claude Code (2.1.317) on a Linux host: /help, the /model menu,
# an AskUserQuestion prompt and a Bash permission prompt. help-2.1.327.screen is help.screen with the footer line Claude Code 2.1.327's
# /help printed in a live run ("←/→ to switch · Esc to close"): a dialog ends in "Esc to cancel" or "Esc to close". askuserquestion-border.screen and
# rc-menu-continue-border.screen are those captures with the border line a later Claude Code draws under the hint (made here, not captured: the first one
# gives the 74 bytes a live send reported as a draft). askuserquestion-titled-border.screen is a saved AskUserQuestion pane, its text and title
# replaced, whose border under the hint carries the session title. The functions run here for real, in a fresh bash, with tmux,
# the screen and sleep faked as shell functions, so no tmux server or Claude session is used.
# Usage: tests/unit-dialog-state.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RS=$ROOT/bin/remote-session
. "$ROOT/tests/lib/host-body.sh"
htext=$(rs_host_text "$ROOT")
ctext=$(rs_caller_text "$ROOT")   # idle's exit list is in the caller's command branches
FX=$(cd "$(dirname "$0")" && pwd)/fixtures-dialog
fns=$(for f in last_event last_time at_prompt pane_footer dialog_open rc_menu_open nodim input_text turn_ended ended_twice limit_shown limit_wait idle_or_dialog dlg_read dlg_asks squeeze screen_state claude_name status_state state_why events_state state question_on_screen question_why code; do
  awk -v f="$f" 'index($0, f "() {") == 1 { on = 1; print; if ($0 ~ /}[[:space:]]*$/ && $0 !~ /{[[:space:]]*$/) on = 0; next }
    on { print; if ($0 ~ /^}/) on = 0 }' <<<"$htext"; done)
[ "$(grep -c '^[a-z_]*() {' <<<"$fns")" = 25 ] || { echo "couldn't read the functions from $ROOT/lib"; exit 2; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
B=$(printf '─%.0s' $(seq 1 40))
# screens that are not captures, built from the same shapes the other unit tests use
printf '❯ do it\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n  ⏸ manual mode on\n' "$B" "$B" > "$t/idle.screen"
printf '❯ do it\n⏺ Bash(sleep 60)\n  ⎿  Running…\n\n%s\n❯ \n%s\n  esc to interrupt\n' "$B" "$B" > "$t/busy.screen"
# idle, with the words quoted in the transcript above the prompt box (a reviewer quoting this tool prints them)
printf '❯ what does it say\n⏺ The dialog ends with "Esc to cancel", so look for those words.\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n  ⏸ manual mode on\n' "$B" "$B" > "$t/quoted.screen"
# a turn that has just ended, with a menu drawn in place of the prompt box (the shape of the real captures, in a state the hook log can't tell)
printf '❯ do it\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n Some menu\n%s\n  Esc to cancel\n' "$B" "$B" > "$t/ended-menu.screen"

# state_of <screen> <last event, or none> [events epoch]: what `state` prints, with TZ=UTC so the event's clock time is fixed
state_of() {
  local ev=none
  rm -f "$t/x.events"
  [ "$2" = none ] || echo "${3:-1700000000} $2" > "$t/x.events"
  TZ=UTC bash -s <<EOF
set -uo pipefail
S=rs-x EV=$t/x.events
$fns
pane() { cat "$1"; }
tm() { case \$1 in has-session) return 0 ;; display) echo claude ;; capture-pane) cat "$1" ;; esac; }
sleep() { :; }
state
EOF
}
check() { # <what> <got> <want>
  [ "$2" = "$3" ] && ok "$1: $2" || bad "$1: got '$2', want '$3'"
}

# *-2.1.346.screen: real 200x50 captures from a throwaway Haiku session on Linux, 2026-12-12.
# Session links were redacted; setup notices and the scratch-path banner line were removed. Footer lines are unchanged.
echo "== Claude Code 2.1.346's lowercase esc footers (real screen captures)"
for s in permission help rc-menu; do
  got=$(bash -s <<EOF
$fns
pane() { cat "$FX/$s-2.1.346.screen"; }
dialog_open && echo open || echo closed
EOF
)
  check "dialog_open on $s-2.1.346" "$got" open
  # Deliberately changed from the capture: only Esc's initial letter may vary.
  sed 's/esc to/esc TO/g' "$FX/$s-2.1.346.screen" > "$t/$s-upper-to.screen"
  got=$(bash -s <<EOF
$fns
pane() { cat "$t/$s-upper-to.screen"; }
dialog_open && echo open || echo closed
EOF
)
  check "dialog_open rejects uppercase TO on $s-2.1.346" "$got" closed
done
got=$(bash -s <<EOF
$fns
pane() { cat "$FX/permission-2.1.346.screen"; }
at_prompt && echo permission || echo missing
EOF
)
check "at_prompt on permission-2.1.346" "$got" permission
check "permission-2.1.346, no hook log" "$(state_of "$FX/permission-2.1.346.screen" none)" permission
check "help-2.1.346, last event Stop" "$(state_of "$FX/help-2.1.346.screen" Stop)" dialog
check "rc-menu-2.1.346, last event Stop" "$(state_of "$FX/rc-menu-2.1.346.screen" Stop)" dialog

echo "== a fresh start on 2.1.337, no prompt sent, reads idle"
check "start-idle-2.1.337, last event SessionStart" "$(state_of "$FX/start-idle-2.1.337.screen" SessionStart)" idle

echo "== a dialog open reads dialog, in every arm that would say idle"
for s in help help-2.1.327 model askuserquestion; do
  check "$s dialog, last event Stop" "$(state_of "$FX/$s.screen" Stop)" dialog
  check "$s dialog, last event SessionStart" "$(state_of "$FX/$s.screen" SessionStart)" dialog
done
check "a menu after a turn that ended, last event Interrupted" "$(state_of "$t/ended-menu.screen" Interrupted)" dialog
check "a menu after a turn that ended, an old prompt event (the interrupt path)" "$(state_of "$t/ended-menu.screen" UserPromptSubmit)" dialog
check "a menu after a turn that ended, a permission event whose prompt is gone" "$(state_of "$t/ended-menu.screen" Permission)" dialog
check "a menu after a turn that ended, no hook log (the screen read)" "$(state_of "$t/ended-menu.screen" none)" dialog

echo "== AskUserQuestion in the middle of a turn reads busy: the last hook event is its PreToolUse, and no done line is drawn"
check "askuserquestion, a fresh PreToolUse" "$(state_of "$FX/askuserquestion.screen" PreToolUse "$(date +%s)")" busy
check "askuserquestion, a PreToolUse older than 5 s" "$(state_of "$FX/askuserquestion.screen" PreToolUse "$(( $(date +%s) - 30 ))")" busy

# a no-break-space-only line under the dialog's last line does not hide it
printf '❯ do it\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n Some menu\n%s\n  Esc to cancel\n\302\240\n' "$B" "$B" > "$t/nbsp-menu.screen"
check "a menu followed by a no-break-space-only line" "$(state_of "$t/nbsp-menu.screen" Stop)" dialog

echo "== a border line under the dialog's hint does not hide the dialog"
check "askuserquestion with a border under its hint, last event Stop" "$(state_of "$FX/askuserquestion-border.screen" Stop)" dialog
check "the same, last event SessionStart" "$(state_of "$FX/askuserquestion-border.screen" SessionStart)" dialog
check "the /remote-control menu with a border under its hint" "$(state_of "$FX/rc-menu-continue-border.screen" Stop)" dialog

echo "== a border that carries the session's title does not hide the dialog either"
check "askuserquestion with a titled border under its hint, last event Stop" "$(state_of "$FX/askuserquestion-titled-border.screen" Stop)" dialog
check "the same, last event SessionStart" "$(state_of "$FX/askuserquestion-titled-border.screen" SessionStart)" dialog
# the same pane with a space-only line between the hint and the titled border, and with a title that reaches the right edge
awk '/Esc to cancel/ { print; print "   "; next } { print }' "$FX/askuserquestion-titled-border.screen" > "$t/titled-gap.screen"
check "a space-only line between the hint and the titled border" "$(state_of "$t/titled-gap.screen" Stop)" dialog
sed '$ s/ ─$//' "$FX/askuserquestion-titled-border.screen" > "$t/titled-edge.screen"
check "a title that reaches the right edge" "$(state_of "$t/titled-edge.screen" Stop)" dialog
# the /remote-control menu with a titled border
cp "$FX/rc-menu-continue.screen" "$t/rc-titled.screen"; printf '%s a title ─\n' "$B" >> "$t/rc-titled.screen"
check "the /remote-control menu with a titled border under its hint" "$(state_of "$t/rc-titled.screen" Stop)" dialog
# a line that starts with ─ and has a second run of ─ after other text is not a title line: it counts as the pane's footer, so no dialog
cp "$FX/askuserquestion.screen" "$t/two-runs.screen"; printf '── one ── two\n' >> "$t/two-runs.screen"
check "two text runs between borders are not one title" "$(state_of "$t/two-runs.screen" Stop)" idle

echo "== a draft in a box whose border carries a title is a draft"
printf '❯ do it\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ half typed words\n%s a title ─\n  ⏸ manual mode on\n' "$B" "$B" > "$t/titled-draft.screen"
check "a draft above a titled border with a status line under it" "$(state_of "$t/titled-draft.screen" Stop)" idle
sed '$d' "$t/titled-draft.screen" > "$t/titled-draft-bare.screen"
check "a draft above a titled border with nothing under it" "$(state_of "$t/titled-draft-bare.screen" Stop)" idle
# the hint's words quoted in the transcript, above a draft in a titled box: still no dialog
printf '❯ what does it say\n⏺ The dialog ends with "Esc to cancel".\n\n%s\n❯ half typed words\n%s a title ─\n  ⏸ manual mode on\n' "$B" "$B" > "$t/titled-quoted.screen"
check "Esc to cancel quoted above a draft in a titled box" "$(state_of "$t/titled-quoted.screen" Stop)" idle

echo "== a dialog is read only where Claude Code draws one"
# Synthetic transcript quotes: a numbered Yes list and lowercase hint are not a permission prompt.
for hint in 'esc to cancel' 'esc to close'; do
  printf '❯ show the choices\n⏺ The choices are:\n  1. Yes\n  2. No\nThe dialog says "%s".\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n  ⏸ manual mode on\n' "$hint" "$B" "$B" > "$t/quoted-lowercase.screen"
  check "$hint quoted above an idle prompt with 1. Yes" "$(state_of "$t/quoted-lowercase.screen" Stop)" idle
  got=$(bash -s <<EOF
$fns
pane() { cat "$t/quoted-lowercase.screen"; }
at_prompt && echo permission || echo absent
EOF
)
  check "at_prompt rejects quoted $hint with 1. Yes" "$got" absent
done
# the words above a prompt box that has nothing under it: skipping the box's border must not reach past the box
printf '❯ what does it say\n⏺ The dialog ends with "Esc to cancel", so look for those words.\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n' "$B" "$B" > "$t/quoted-bare.screen"
check "Esc to cancel quoted above a prompt box with no line under it" "$(state_of "$t/quoted-bare.screen" Stop)" idle
check "Esc to cancel quoted in the transcript above the prompt box, last event Stop" "$(state_of "$t/quoted.screen" Stop)" idle
check "the same, no hook log" "$(state_of "$t/quoted.screen" none)" idle
check "an idle screen" "$(state_of "$t/idle.screen" Stop)" idle

echo "== the Remote Control menu (it ends Esc to continue) is a dialog, read only where Claude Code draws it"
check "the /remote-control menu, Continue selected" "$(state_of "$FX/rc-menu-continue.screen" Stop)" dialog
check "the /remote-control menu, Disconnect selected" "$(state_of "$FX/rc-menu-disconnect.screen" Stop)" dialog
# idle, with the menu's lines quoted in the transcript above the prompt box
printf '❯ show me the menu\n⏺ It reads "Disconnect this session", and the footer says Enter to select · Esc to continue\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n  ⏸ manual mode on\n' "$B" "$B" > "$t/quoted-menu.screen"
check "the menu's words quoted above the prompt box" "$(state_of "$t/quoted-menu.screen" Stop)" idle

# rc_menu_open on its own: the menu is open only where Claude Code draws it, not when its words are quoted in the transcript
menu_open() { # <screen>: open or closed
  bash -s <<EOF
$fns
pane() { cat "$1"; }
rc_menu_open && echo open || echo closed
EOF
}
check "rc_menu_open on the menu, Continue selected" "$(menu_open "$FX/rc-menu-continue.screen")" open
check "rc_menu_open on the menu, Disconnect selected" "$(menu_open "$FX/rc-menu-disconnect.screen")" open
check "rc_menu_open on the menu with a border under its hint" "$(menu_open "$FX/rc-menu-continue-border.screen")" open
check "rc_menu_open on the menu's words quoted above the prompt box" "$(menu_open "$t/quoted-menu.screen")" closed
check "rc_menu_open on an idle screen" "$(menu_open "$t/idle.screen")" closed
# the hint alone, without the menu's own line, is not the menu
grep -v "Disconnect this session" "$FX/rc-menu-continue.screen" > "$t/hint-only.screen"
check "rc_menu_open on a screen with the hint but no Disconnect line" "$(menu_open "$t/hint-only.screen")" closed

echo "== the other states keep their words"
check "a turn running" "$(state_of "$t/busy.screen" UserPromptSubmit "$(date +%s)")" busy
check "a real permission prompt" "$(state_of "$FX/permission.screen" Permission)" permission
check "a real permission prompt, no hook log" "$(state_of "$FX/permission.screen" none)" permission

echo "== approve reads the permission dialog's text, with or without a border under it"
# the two border screens are permission.screen with that border added (made here, not captured)
approve_branch=$(sed -n '/^approve)$/,/;;$/p' <<<"$htext")
[ -n "$approve_branch" ] || { echo "couldn't read the approve branch from $ROOT/lib"; exit 2; }
# approve_on <screen> <expect>: runs approve's own branch with the screen and the keys faked; sets out, rc and keys
approve_on() {
  rm -f "$t/keys"; : > "$t/x.events"
  out=$(bash -s 2>&1 <<EOF
set -uo pipefail
S=rs-x EV=$t/x.events
$fns
sess() { :; }; no_cloud() { :; }; say() { echo "\$*"; }; fail() { echo "\$*"; exit 5; }; sleep() { :; }
state() { echo permission; }; state_q() { w="permission screen"; st=permission; }; claude_suspended() { return 1; }
pane() { if [ -e "$t/keys" ] && [ -n "${NEXT:-}" ]; then cat "${NEXT:-}"; else cat "$1"; fi; }
tm() { echo "\$*" >> "$t/keys"; }
# the dialog closes once the key is sent, unless NEXT names the screen that follows it
at_prompt() { [ ! -e "$t/keys" ] || [ -n "${NEXT:-}" ]; }
set -- x "$2"
case approve in
$approve_branch
esac
EOF
); rc=$?; keys=$(cat "$t/keys" 2>/dev/null)
}
CAP='touch capfile && ls -l capfile'   # the whole command those three screens ask for
for s in permission permission-border permission-titled-border; do
  approve_on "$FX/$s.screen" "$CAP"
  [ "$rc" = 0 ] && grep -q '^approved:' <<<"$out" && grep -q 'Bash command' <<<"$out" && grep -q 'touch capfile && ls -l capfile' <<<"$out" && grep -q 'Enter' <<<"$keys" \
    && ok "$s: approve --expect finds the dialog's text and presses Enter" || bad "$s: exit $rc, keys [$keys]: $out"
  grep -qE 'Crunched|startup notice|Esc to cancel' <<<"$out" && bad "$s: the printed dialog holds more than the dialog: $out" || ok "$s: the printed dialog holds neither the transcript nor the hint"
  approve_on "$FX/$s.screen" "rm -rf"
  [ "$rc" = 5 ] && grep -q "doesn't ask for exactly 'rm -rf'" <<<"$out" && [ -z "$keys" ] && ok "$s: a text that is not there is refused, nothing pressed" || bad "$s, rm -rf: exit $rc, keys [$keys]: $out"
  approve_on "$FX/$s.screen" "startup notice"
  [ "$rc" = 5 ] && [ -z "$keys" ] && ok "$s: words only in the transcript above are refused" || bad "$s, transcript words: exit $rc, keys [$keys]: $out"
done
# the highlight moved to option 2, with a border under the dialog: the dialog's text is found, and nothing is pressed
sed -e 's/❯ 1\. Yes/  1. Yes/' -e 's/^   2\. Yes/ ❯ 2. Yes/' "$FX/permission-border.screen" > "$t/on-two.screen"
approve_on "$t/on-two.screen" "touch capfile"
[ "$rc" = 5 ] && grep -q "highlight isn't on" <<<"$out" && [ -z "$keys" ] && ok "highlight on option 2 under a border: refused, nothing pressed" || bad "highlight on 2: exit $rc, keys [$keys]: $out"
# a second "1. Yes" line under the options, in the same block, does not widen the text approve checks
{ cat "$FX/permission.screen"; printf 'words below the options\n  1. Yes\n'; } > "$t/second-yes.screen"
approve_on "$t/second-yes.screen" "words below the options"
[ "$rc" = 5 ] && [ -z "$keys" ] && ok "only the text above the first 1. Yes counts" || bad "second 1. Yes: exit $rc, keys [$keys]: $out"

# the highlight is read from the live dialog's own block: a "❯ 1. Yes" quoted in the transcript, or left by an earlier dialog,
# does not stand for it (permission-quoted-yes.screen: made here, not captured; the live dialog's highlight is on "2. No")
refused_highlight() { # <what> <screen>
  approve_on "$2" "$CAP"
  [ "$rc" = 5 ] && grep -q "highlight isn't on" <<<"$out" && [ -z "$keys" ] && ok "$1: refused, nothing pressed" || bad "$1: exit $rc, keys [$keys]: $out"
}
approved() { # <what> <screen>
  approve_on "$2" "$CAP"
  [ "$rc" = 0 ] && grep -q '^approved:' <<<"$out" && grep -q 'Enter' <<<"$keys" && ok "$1: approved" || bad "$1: exit $rc, keys [$keys]: $out"
}
refused_highlight "a quoted ❯ 1. Yes above a dialog highlighted on 2. No" "$FX/permission-quoted-yes.screen"
sed 's/^ ❯ 2\. No/   2. No/' "$FX/permission-quoted-yes.screen" > "$t/no-mark.screen"
refused_highlight "no highlighted option in the dialog, a ❯ 1. Yes above it" "$t/no-mark.screen"
sed 's/^   2\. Yes/ ❯ 2. Yes/' "$FX/permission.screen" > "$t/two-marks.screen"
refused_highlight "two highlighted options in the dialog" "$t/two-marks.screen"
# each border starts a new block: with the live dialog's highlight on "1. Yes", the quoted and earlier ones above it do not count against it
sed -e 's/^   1\. Yes$/ ❯ 1. Yes/' -e 's/^ ❯ 2\. No/   2. No/' "$FX/permission-quoted-yes.screen" > "$t/quoted-on-yes.screen"
approved "on 1. Yes under a quoted ❯ 1. Yes" "$t/quoted-on-yes.screen"
# a dialog with no border at all
grep -v '^────────' "$FX/permission.screen" > "$t/no-border.screen"
approve_on "$t/no-border.screen" ""
[ "$rc" = 0 ] && grep -q Enter <<<"$keys" && ok "a dialog with no border, no --expect: approved" || bad "no border: exit $rc: $out"
approve_on "$t/no-border.screen" "$CAP"
[ "$rc" = 5 ] && grep -q "top isn't on the screen" <<<"$out" && [ -z "$keys" ] && ok "a dialog with no border, --expect: refused" || bad "no border, expect: exit $rc: $out"
sed -e 's/❯ 1\. Yes/  1. Yes/' -e 's/^   2\. Yes/ ❯ 2. Yes/' "$t/no-border.screen" > "$t/no-border-on-two.screen"
refused_highlight "a dialog with no border, highlighted on 2" "$t/no-border-on-two.screen"

# a later dialog with its own highlighted option and no "1. Yes" (a question), under a quoted ❯ 1. Yes: the earlier answer must not stand
{ printf '   touch capfile\n   ❯ 1. Yes\n%s\n Which colour?\n ❯ 1. Red\n   2. Blue\n\n Esc to cancel\n' "$B"; } > "$t/question-below.screen"
refused_highlight "a question highlighted under a quoted ❯ 1. Yes" "$t/question-below.screen"

echo "== the screen check: a question's footer says Enter to select, a permission prompt's never does"
# on_screen <screen>: what question_on_screen says for it
on_screen() {
  bash -s 2>&1 <<EOF
$fns
pane() { cat "$1"; }
if question_on_screen; then echo question; else echo no; fi
EOF
}
for f in "$FX"/askuserquestion*.screen; do
  if [ "$(on_screen "$f")" = question ]; then ok "$(basename "$f"): a question"; else bad "$(basename "$f"): not read as a question"; fi
done
sed 's/1\. Red/1. Yes/' "$FX/askuserquestion.screen" > "$t/ask-yes.screen"
if [ "$(on_screen "$t/ask-yes.screen")" = question ]; then ok "a question whose first option is 1. Yes: a question"; else bad "ask-yes: not read as a question"; fi
for f in "$FX"/permission*.screen; do
  if [ "$(on_screen "$f")" = no ]; then ok "$(basename "$f"): not a question"; else bad "$(basename "$f"): read as a question"; fi
done
# approve on that question's screen: no key, the refusal names the question
approve_on "$t/ask-yes.screen" ""
if [ "$rc" = 5 ] && [ -z "$keys" ] && grep -q 'asking a question' <<<"$out"; then ok "approve on a question: no key, exit 5, names it"; else bad "approve on a question: exit $rc, keys [$keys]: $out"; fi

echo "== approve --expect matches the whole command, not a part of it"
refused_expect() { # <what> <screen> <expect>
  approve_on "$2" "$3"
  [ "$rc" = 5 ] && grep -qF "doesn't ask for exactly '$3'" <<<"$out" && [ -z "$keys" ] && ok "$1: refused, nothing pressed" || bad "$1: exit $rc, keys [$keys]: $out"
}
expect_ok() { # <what> <screen> <expect>
  approve_on "$2" "$3"
  [ "$rc" = 0 ] && grep -q '^approved:' <<<"$out" && grep -q 'Enter' <<<"$keys" && ok "$1: approved" || bad "$1: exit $rc, keys [$keys]: $out"
}
# the dialog holds the expected command and more
refused_expect "a command with more appended" "$FX/permission.screen" "touch capfile"
refused_expect "the description line" "$FX/permission.screen" "Create empty file capfile in working directory"
refused_expect "an expect of spaces only" "$FX/permission.screen" "   "
expect_ok "extra spaces around and inside the expected command" "$FX/permission.screen" "  touch capfile  &&  ls -l capfile "
# real 2.1.346 captures: a command wrapped at words, one token cut mid-way, a command of two lines
words=$(printf 'captured-word-%02d ' $(seq 1 24)); words="touch ${words% }"
token="touch captured-$(printf 'x%.0s' $(seq 1 237))"   # the session wrote 237, not the 230 asked for
two=$(printf 'touch captured-one\ntouch captured-two')
expect_ok "a command wrapped at words over three lines" "$FX/permission-wrapped-2.1.346.screen" "$words"
refused_expect "the same without its last word" "$FX/permission-wrapped-2.1.346.screen" "${words% *}"
expect_ok "a long word cut over two lines" "$FX/permission-hard-wrapped-2.1.346.screen" "$token"
refused_expect "the same with a space where it was cut" "$FX/permission-hard-wrapped-2.1.346.screen" "${token:0:196} ${token:196}"
expect_ok "a command of two lines" "$FX/permission-two-lines-2.1.346.screen" "$two"
refused_expect "its first line alone" "$FX/permission-two-lines-2.1.346.screen" "touch captured-one"
# a dialog with no command: the line under its title
expect_ok "a file dialog, by its path" "$FX/permission-write-2.1.346.screen" "captured-write"
refused_expect "a file dialog, by a part of its path" "$FX/permission-write-2.1.346.screen" "captured"
refused_expect "a file dialog, by what the file holds" "$FX/permission-write-2.1.346.screen" "1 hello"
expect_ok "a fetch dialog, by the line under its title" "$FX/permission-fetch-2.1.346.screen" "Claude wants to fetch content from example.com"
# a command that draws its own closing line and a Yes option: everything up to the dialog's own options counts
awk '/^ touch capfile/ { print; print "╌╌╌╌╌╌╌╌"; print "   1. Yes"; print " && rm -rf x"; next } { print }' "$FX/permission.screen" > "$t/fake-end.screen"
refused_expect "a command drawing its own end" "$t/fake-end.screen" "$CAP"

# the top of a tall dialog scrolled off the pane, leaving a command's own drawn line and its end: nothing to compare it with
printf '╌╌╌╌╌╌╌╌\n %s\n╌╌╌╌╌╌╌╌\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel\n' "$CAP" > "$t/scrolled.screen"
approve_on "$t/scrolled.screen" "$CAP"
[ "$rc" = 5 ] && grep -q "top isn't on the screen" <<<"$out" && [ -z "$keys" ] && ok "a dialog with its top off the screen: refused" || bad "scrolled off: exit $rc, keys [$keys]: $out"

# a command dialog that draws no lines (not what 2.1.317 or later draws): its second line is the model's own words
printf '%s\n Bash command\n touch capfile\n rm -rf x\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel\n' "$B" > "$t/no-lines.screen"
refused_expect "a command dialog with no drawn lines" "$t/no-lines.screen" "touch capfile"
refused_expect "spaces only against nothing to compare" "$t/no-lines.screen" "   "

# a line that filled its row, then one wrapped at a word: the space the wrap kept is the only one between them
fill=$(printf 'y%.0s' $(seq 1 36))
printf '%s\n Bash command\n╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌\n │ %s\n │  zz\n╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel\n' "$B" "$fill" > "$t/full-then-space.screen"
expect_ok "a full line, then a word wrap" "$t/full-then-space.screen" "$fill zz"
# a tool dialog that draws no lines: the line under its title
printf '%s\n Tool use\n server - delete(all) (MCP)\n Deletes things\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel\n' "$B" > "$t/tool.screen"
expect_ok "a tool dialog, by the line under its title" "$t/tool.screen" "server - delete(all) (MCP)"
refused_expect "a tool dialog, by its description" "$t/tool.screen" "Deletes things"

# a file dialog whose path wrapped: the whole path, not its first row
printf '%s\n Create file\n /home/user/a-very-long-folder-name-xx\n /authorized_keys\n╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌\n  1 hi\n╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌\n Do you want to create it?\n ❯ 1. Yes\n   2. No\n\n Esc to cancel\n' "$B" > "$t/long-path.screen"
refused_expect "a wrapped path, by its first row alone" "$t/long-path.screen" "/home/user/a-very-long-folder-name-xx"

echo "== another dialog right after Enter is reported as approved, and logs no Approved event over its own"
NEXT=$FX/permission-wrapped-2.1.346.screen; export NEXT
approve_on "$FX/permission.screen" "$CAP"
[ "$rc" = 0 ] && grep -qF 'approved; another dialog is now up: read it with screen' <<<"$out" && grep -qF 'touch capfile && ls -l capfile' <<<"$out" && [ "$(grep -c Enter <<<"$keys")" = 1 ] \
  && ok "the next dialog: approved, one Enter" || bad "next dialog: exit $rc, keys [$keys]: $out"
! grep -q ' Approved' "$t/x.events" && ok "no Approved event" || bad "Approved logged: $(cat "$t/x.events")"
NEXT=$FX/permission.screen
approve_on "$FX/permission.screen" "$CAP"
[ "$rc" = 5 ] && grep -q 'still up' <<<"$out" && ok "the same dialog still there: still up" || bad "same dialog: exit $rc: $out"
NEXT=$t/idle.screen
approve_on "$FX/permission.screen" "$CAP"
[ "$rc" = 5 ] && grep -q 'still up' <<<"$out" && ok "a read with no dialog in it is not another dialog" || bad "no dialog read: exit $rc: $out"
unset NEXT

echo "== codes"
codes=$(bash -s <<EOF
$fns
for w in idle busy permission exited typed limit dialog question nonsense; do echo "\$w=\$(code \$w)"; done | tr '\n' ' '
EOF
)
check "state codes" "$codes" "idle=0 busy=1 permission=2 exited=3 typed=6 limit=7 dialog=9 question=9 nonsense=4 "

echo "== no dialog capture reads as the wait at a usage limit"
# dialog_open and at_prompt differ from before only where limit_wait is true, so each capture reads as it did
for f in "$FX"/*.screen; do
  got=$(bash -s <<EOF
set -uo pipefail
S=rs-x
$fns
pane() { cat "$f"; }
limit_wait < "$f" && echo wait
limit_shown && echo limit
echo read
EOF
)
  check "${f##*/}" "$got" read
done

echo "== guard: the pane's footer is read in one place, pane_footer"
# footer_copies <host text>: the lines outside pane_footer that rewrite ─ in a line (gsub), as the old footer awk and pane_footer's do to drop
# border lines. debt: a copy written another way (sub, a regex match on ─) passes; upgrade: the footer from a status mod (rs-status-mod)
footer_copies() { awk '/^pane_footer\(\) \{/ { on = 1 } !on { print } on && /^}/ { on = 0 }' <<<"$1" | grep -cE 'gsub\(/[^/]*─' ; }
check "no second copy of the footer read in lib/host-*.sh" "$(footer_copies "$htext")" 0
check "the guard bites on the old dialog_open line put back" "$(footer_copies "$htext
old() { pane | LC_ALL=C awk '{ t = \$0; gsub(/\302\240|─/, \"\", t) }'; }")" 1
check "the guard bites on a copy of pane_footer's own awk" "$(footer_copies "$htext
copy() { pane | LC_ALL=C awk '{ t = \$0; gsub(/─/, \"x\", t) }'; }")" 1

echo "== guard: every state word has its own code, in code() and in idle's exit list"
# the words state_why, events_state and screen_state() can print, and the two the idle command adds (missing, typed)
words=$(sed -n '/^idle_or_dialog() {/p;/^screen_state() {/p;/^state_why() {/,/^}/p;/^events_state() {/,/^}/p' <<<"$htext" | grep -oE 'echo "?(idle|busy|permission|exited|missing|limit|dialog)\b' | tr -d '"' | awk '{print $2}'; echo typed)
words=$(sort -u <<<"$words" | tr '\n' ' ')
check "state words found" "$words" "busy dialog exited idle limit missing permission typed "
for w in $words; do
  codeline=$(sed -n '/^code() {/p' <<<"$htext")
  # missing is the one word code() leaves to its default (4), which idle's exit list spells out
  { [ "$w" = missing ] || grep -qE "(^|[ ;{])$w\) echo [0-9]+" <<<"$codeline"; } && ok "code() has $w" || bad "code() has no code for $w"
  grep -qE "case \"\\\$out:\\\$rc\" in (.*[ |])?$w:[0-9]" <<<"$ctext" && ok "idle's exit list has $w" || bad "idle's exit list has no entry for $w"
done
rs_summary
