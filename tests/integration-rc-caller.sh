#!/usr/bin/env bash
# integration-rc-caller.sh: the caller's side of `rc <name> on|off [--title T]`, offline. The real script runs with a host that is only a
# name and an ssh that records the body it would send, so what `rc` asks of the host is read from that body: the title (on: the
# --title text or nothing; off: <host>-<name>), the word on or off, and a usage error (64) for anything malformed, before any ssh. The host side
# is tests/unit-rc-switch.sh. With a reply file the stand-in also answers like a host, so `rc <name> state` and `rc <name> off` show what the client does with each answer and code. Usage: tests/integration-rc-caller.sh
# shellcheck disable=SC2015  # "cond && ok || bad": ok only echoes and counts, so bad never runs after it
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
RS=${RS_BIN:-$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session}   # RS_BIN: an older script to run the same checks on (default: this tree's)
rs_tmpdir

echo "== the caller: usage, and the title it sends"
mkdir -p "$t/bin"
# the stand-in records the body; with a reply file it also prints the file's first line and exits with the code in reply.code
printf '#!/usr/bin/env bash\ncat > "%s/body"\n[ -e "%s/reply" ] && head -n 1 "%s/reply"\n[ -e "%s/reply.code" ] && exit "$(cat "%s/reply.code")"\nexit 0\n' "$t" "$t" "$t" "$t" "$t" > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
rsc() { out=$(PATH=$t/bin:$PATH REMOTE_SESSION_HOST=myhost XDG_CONFIG_HOME=$t/xdg "$RS" "$@" 2>&1); rc=$?; }
for args in "rc" "rc n" "rc n maybe" "rc n on --title" "rc n on --title ''" "rc n on --title '   '" "rc n on extra" "rc n off --title T" "rc n on --title A --title B"; do
  # shellcheck disable=SC2086
  rm -f "$t/body"; eval "rsc $args"
  [ "$rc" = 64 ] && grep -q 'remote-session rc' <<<"$out" && [ ! -e "$t/body" ] && ok "$args: 64, with the usage" || bad "$args: exit $rc: $out"
done
for title in $'a\nb' $'a\033[201~b' $'a\tb'; do
  rm -f "$t/body"; rsc rc mysess on --title "$title"
  [ "$rc" = 64 ] && grep -q 'control character' <<<"$out" && [ ! -e "$t/body" ] && ok "a title with a control character is refused (64), nothing sent: $(printf %q "$title")" || bad "control title $(printf %q "$title"): exit $rc: $out"
done
rm -f "$t/body"; rsc rc mysess on
[ "$rc" = 0 ] && grep -q "rc mysess on ''" "$t/body" 2>/dev/null && ok "no --title: the host is sent an empty title" || bad "no title: exit $rc, body: $(grep -c . "$t/body" 2>/dev/null)"
rm -f "$t/body"; rsc rc mysess on --title "my title"
[ "$rc" = 0 ] && grep -q "rc mysess on my\\\\ title" "$t/body" 2>/dev/null && ok "--title T is sent as given" || bad "--title: exit $rc"
rm -f "$t/body"; rsc rc mysess off
[ "$rc" = 0 ] && grep -q "rc mysess off myhost-mysess" "$t/body" 2>/dev/null && ok "off is sent too" || bad "off: exit $rc"

echo "== rc state: the dispatcher passes the host's answer and code through, and refuses a word and code that disagree"
# reply <text> <code>: what the host would print and exit with
reply() { printf '%s\n' "$1" > "$t/reply"; printf '%s\n' "$2" > "$t/reply.code"; }
# state_case <host text> <host code> <want text> <want exit>
state_case() {
  reply "$1" "$2"; rsc rc mysess state
  [ "$rc" = "$4" ] && [ "$out" = "$3" ] && ok "state: host '$1' ($2) -> '$3', exit $4" || bad "state: host '$1' ($2): want '$3' exit $4, got '$out' exit $rc"
}
state_case "on" 0 "on" 0
state_case "off" 1 "off" 1
state_case "unknown" 2 "unknown" 2
state_case "missing" 4 "missing" 4
state_case "on (menu open)" 0 "on (menu open)" 0
state_case "on (last set by remote-session)" 0 "on (last set by remote-session)" 0
state_case "off (last set by remote-session)" 1 "off (last set by remote-session)" 1
state_case "junk" 0 "junk" 5
state_case "on (menu open)" 1 "on (menu open)" 5
state_case "on (something else)" 0 "on (something else)" 5

echo "== rc off: the host's message and code pass through"
# off_case <host text> <host code>
off_case() {
  reply "$1" "$2"; rsc rc mysess off
  [ "$rc" = "$2" ] && [ "$out" = "$1" ] && ok "off: '$1' ($2) passed through" || bad "off: host '$1' ($2): got '$out' exit $rc"
}
off_case "Remote Control is off (its menu was open)" 0
off_case "Remote Control was on; it is off now" 0
off_case "dialog" 9
off_case "Remote Control was off: switched on for a moment and back off" 0
rm -f "$t/reply" "$t/reply.code"

rs_summary
