#!/usr/bin/env bash
# integration-ssh-keepalive.sh: every ssh call remote-session makes has a time limit on a dead link, not only on connecting.
# With ConnectTimeout alone, a link that dropped mid-command (a network change, a laptop that slept) held idle, send or start
# until TCP gave up, which can take hours. The fake ssh records its arguments and exits 255, as ssh does when its keepalives
# go unanswered; the test checks the options are passed, that they end a dead link within two minutes, and that the 255
# comes back as exit 5. No tmux, no host, no network. Usage: tests/integration-ssh-keepalive.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
rs_tmpdir
unset REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET
export HOME=$t/home XDG_CONFIG_HOME=$t/home/.config PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME" "$t/bin"
# the fake ssh: one argument a line, then the exit a dead link gives
cat > "$t/bin/ssh" <<EOS
#!/usr/bin/env bash
cat > /dev/null; printf '%s\n' "\$@" > "$t/argv"; exit 255
EOS
chmod +x "$t/bin/ssh"
# opt <name>: the value ssh was given for -o <name>=<value>, or nothing
opt() { awk -v n="$1" 'prev == "-o" && index($0, n "=") == 1 { print substr($0, length(n) + 2) } { prev = $0 }' "$t/argv"; }

for args in "idle kk" "send kk hello" "start kk sub --mode default --no-remote-control"; do
  echo "== $args"
  rm -f "$t/argv"
  # shellcheck disable=SC2086
  "$RS" $args >/dev/null 2>"$t/err"; rc=$?
  out=$(cat "$t/err")
  [ "$rc" = 5 ] && grep -q 'ssh to fake-host failed' <<<"$out" && ok "a dead link (ssh 255) exits 5, saying ssh failed" || bad "exit $rc: $out"
  [ "$(opt BatchMode)" = yes ] && [ "$(opt ConnectTimeout)" = 10 ] && ok "BatchMode and ConnectTimeout are kept" || bad "argv: $(tr '\n' ' ' < "$t/argv" 2>/dev/null)"
  iv=$(opt ServerAliveInterval) n=$(opt ServerAliveCountMax)
  [[ $iv =~ ^[1-9][0-9]*$ && $n =~ ^[1-9][0-9]*$ ]] && [ $((iv * n)) -le 120 ] \
    && ok "ServerAliveInterval=$iv and ServerAliveCountMax=$n end a dead link within $((iv * n))s" || bad "keepalive options: interval '$iv', count '$n': $(tr '\n' ' ' < "$t/argv" 2>/dev/null)"
done
# start is the last of the loop above, so $t/err is its stderr
[ "$(tail -n 1 "$t/err")" = 'remote-session: start-left: unknown' ] && ok "start's dead link still ends stderr with start-left: unknown" || bad "start: $out"

rs_summary
