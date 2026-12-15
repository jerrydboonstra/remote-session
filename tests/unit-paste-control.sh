#!/usr/bin/env bash
# unit-paste-control.sh: text bound for a Claude session's prompt box doesn't start with "!" (Claude Code's shell mode: the
# Enter after the paste would run it on the host) and holds no control character but newline, tab and CR (an escape can end
# the bracketed paste early). The caller refuses such a start prompt or send text with 64 before any ssh (the host is a name
# that never resolves), and the host's own paste_safe(), lifted out of the host files, refuses it again with 5 and passes
# plain multi-line text, a slash command and a "!" later in the text, in any locale. No tmux, ssh or claude runs.
# Usage: tests/unit-paste-control.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RS=$ROOT/bin/remote-session
. "$ROOT/tests/lib/bang-prefixes.sh"
rs_tmpdir
unset REMOTE_SESSION_MODEL; export REMOTE_SESSION_HOST=no-such-host.invalid XDG_CONFIG_HOME=$t/xdg
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }
breakout=$'look\e[201~!touch /tmp/rs-pwned\r'

echo "== the caller refuses a control character in Claude text (64), before any ssh"
rs send n "$breakout"
[ "$rc" = 64 ] && grep -q 'the message may not hold control characters' <<<"$out" && ok "send: an escape and the paste's end marker are refused" || bad "send breakout: exit $rc: $out"
out=$(printf '%s' "$breakout" | "$RS" send n - 2>&1); rc=$?
[ "$rc" = 64 ] && grep -q 'the message may not hold control characters' <<<"$out" && ok "send -: the same text on stdin is refused" || bad "send - breakout: exit $rc: $out"
for c in $'\a' $'\b' $'\x7f' $'\x1b'; do
  rs send n "a${c}b"
  [ "$rc" = 64 ] && ok "send: $(printf %q "$c") is refused" || bad "send $(printf %q "$c"): exit $rc: $out"
done
for txt in '!touch /tmp/rs-pwned' '  !touch /tmp/rs-pwned' $'\n!touch /tmp/rs-pwned'; do
  rs send n "$txt"
  [ "$rc" = 64 ] && grep -q 'the message may not start with "!"' <<<"$out" && ok "send: $(printf %q "$txt") (shell mode) is refused" || bad "send $(printf %q "$txt"): exit $rc: $out"
done
rs start n d --mode default '!id'
[ "$rc" = 64 ] && grep -q 'the prompt may not start with "!"' <<<"$out" && ok "start: a prompt starting with ! is refused" || bad "start !: exit $rc: $out"
rs start n d --mode default "$breakout"
[ "$rc" = 64 ] && grep -q 'the prompt may not hold control characters' <<<"$out" && ! grep -q 'start-left' <<<"$out" && ok "start: a prompt with an escape is refused, with no start-left line" || bad "start breakout: exit $rc: $out"
rs start n d --mode default --cli codex "$breakout"
[ "$rc" = 64 ] && grep -q 'Codex prompt may not hold control characters' <<<"$out" && ok "start --cli codex keeps its own check" || bad "start codex breakout: exit $rc: $out"

echo "== the host's paste_safe() refuses it too (5), and passes plain text"
psfn=$(cat "$ROOT/lib/host-2-screen.sh")
# hostcheck <locale> <text>: paste_safe with fail() faked as the host's; prints what it said and its exit status
hostcheck() {
  LC_ALL=$1 PSFN=$psfn bash -c 'fail() { echo "remote-session: $*"; exit 5; }
eval "$PSFN"; paste_safe "$1" "the message"' hostcheck "$2" 2>&1; echo "rc $?"
}
r=$(hostcheck C "$breakout")
grep -q 'rc 5' <<<"$r" && grep -q 'nothing was typed' <<<"$r" && ok "the breakout text is refused (5)" || bad "host breakout: $r"
for loc in C C.UTF-8; do
  r=$(hostcheck "$loc" $'line one\n\tindented\r\nline three: café · 🚀')
  [ "$r" = "rc 0" ] && ok "LC_ALL=$loc: newline, tab, CR and UTF-8 text pass" || bad "LC_ALL=$loc plain text: $r"
done
r=$(hostcheck C '!touch /tmp/rs-pwned')
grep -q 'rc 5' <<<"$r" && grep -q 'starts with "!"' <<<"$r" && ok "a leading ! is refused (5)" || bad "host !: $r"
for txt in '/compact' 'ok! then run !this'; do
  r=$(hostcheck C "$txt")
  [ "$r" = "rc 0" ] && ok "$(printf %q "$txt") passes" || bad "host $(printf %q "$txt"): $r"
done
r=$(hostcheck C "")
[ "$r" = "rc 0" ] && ok "an empty prompt (a start with none) passes" || bad "host empty: $r"

# Call plain_text directly: allowed controls must return without reaching a host.
callercheck() (
  export LC_ALL=$1
  . "$ROOT/lib/caller-1-helpers.sh"
  die() { echo "remote-session: $*"; exit 64; }
  plain_text "$2" 'the message'
)
for loc in "${bang_locales[@]}"; do
  for lead in "${bang_prefixes[@]}"; do
    label="$(printf %q "$lead")! under $loc"
    rc=0; r=$(callercheck "$loc" "$lead!id") || rc=$?
    [ "$rc" = 64 ] && [ "$r" = 'remote-session: the message may not start with "!": Claude Code runs a line that starts with ! as a shell command on the host' ] \
      && ok "caller refuses $label" || bad "caller $label: exit $rc: $r"
    r=$(hostcheck "$loc" "$lead!id")
    [ "$r" = $'remote-session: the message starts with "!", which Claude Code runs as a shell command; nothing was typed\nrc 5' ] \
      && ok "host refuses $label" || bad "host $label: $r"
  done
  for txt in $'\xef\xbb\xbfhello!' $'\xef\xbb\xbf/compact' 'ok! then run !this' ''; do
    rc=0; r=$(callercheck "$loc" "$txt") || rc=$?
    [ "$rc" = 0 ] && ok "caller accepts $(printf %q "$txt") under $loc" || bad "caller control: exit $rc: $r"
    r=$(hostcheck "$loc" "$txt")
    [ "$r" = 'rc 0' ] && ok "host accepts $(printf %q "$txt") under $loc" || bad "host control: $r"
  done
done

rs_summary
