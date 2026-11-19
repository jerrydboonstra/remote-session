#!/usr/bin/env bash
# integration-rc-caller.sh: the caller's side of `rc <name> on|off [--title T]`, offline. The real script runs with a host that is only a
# name and an ssh that records the body it would send, so what `rc` asks of the host is read from that body: the title (default
# <host>-<name>, as start names it), the word on or off, and a usage error (64) for anything malformed, before any ssh. The host side
# is tests/unit-rc-switch.sh. Usage: tests/integration-rc-caller.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
rs_tmpdir

echo "== the caller: usage, and the title it sends"
mkdir -p "$t/bin"
printf '#!/usr/bin/env bash\ncat > "%s/body"\nexit 0\n' "$t" > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
rsc() { out=$(PATH=$t/bin:$PATH REMOTE_SESSION_HOST=myhost XDG_CONFIG_HOME=$t/xdg "$RS" "$@" 2>&1); rc=$?; }
for args in "rc" "rc n" "rc n maybe" "rc n on --title" "rc n on --title ''" "rc n on extra" "rc n off --title T" "rc n on --title A --title B"; do
  # shellcheck disable=SC2086
  eval "rsc $args"
  [ "$rc" = 64 ] && grep -q 'remote-session rc' <<<"$out" && ok "$args: 64, with the usage" || bad "$args: exit $rc: $out"
done
for title in $'a\nb' $'a\033[201~b' $'a\tb'; do
  rm -f "$t/body"; rsc rc mysess on --title "$title"
  [ "$rc" = 64 ] && grep -q 'control character' <<<"$out" && [ ! -e "$t/body" ] && ok "a title with a control character is refused (64), nothing sent: $(printf %q "$title")" || bad "control title $(printf %q "$title"): exit $rc: $out"
done
rm -f "$t/body"; rsc rc mysess on
[ "$rc" = 0 ] && grep -q "rc mysess on myhost-mysess" "$t/body" 2>/dev/null && ok "no --title: the host is sent <host>-<name>" || bad "default title: exit $rc, body: $(grep -c . "$t/body" 2>/dev/null)"
rm -f "$t/body"; rsc rc mysess on --title "my title"
[ "$rc" = 0 ] && grep -q "rc mysess on my\\\\ title" "$t/body" 2>/dev/null && ok "--title T is sent as given" || bad "--title: exit $rc"
rm -f "$t/body"; rsc rc mysess off
[ "$rc" = 0 ] && grep -q "rc mysess off myhost-mysess" "$t/body" 2>/dev/null && ok "off is sent too" || bad "off: exit $rc"

rs_summary
