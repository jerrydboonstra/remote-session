#!/usr/bin/env bash
# ok and bad always return 0, so `A && ok || bad` runs one of them; ps, not pgrep, shows a stopped state; lib/ is sourced by path
# shellcheck disable=SC2015,SC2009,SC1091
# integration-send-suspended.sh: Ctrl-Z in a session stops Claude and puts its shell in front of the pane. Nothing is typed
# into that shell: send, reload, approve, deny and a Remote Control switch refuse, and a Ctrl-Z that lands after the paste
# gets no Enter. stop still ends the session, and fg brings send back. A fake claude (a copy of cat, named as claude's binary
# is) runs as a job of the pane's real login shell, in a throwaway tmux server in local mode; a tmux wrapper logs the keys
# sent and can suspend claude around a paste. Every message is `touch <file in the test's folder>`, so a shell that runs one
# leaves only that mark. Runs offline, on Linux or a Mac. Usage: tests/integration-send-suspended.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
here=${RS_BIN_DIR:-$root/bin}
. "$root/tests/lib/status-state.sh"
rs_tmpdir tmux
# the fake claude's own child outlives its pane, so it is ended on any exit
trap '[ ! -s "$t/child.pid" ] || kill "$(cat "$t/child.pid")" 2>/dev/null; rs_tmux_end; rm -rf "$t"' EXIT
real_tmux=$(command -v tmux)
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
st=$HOME/.local/state/remote-session
mkdir -p "$HOME/runs" "$st" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

rs_claude_copy cat "$t/cat/claude"
rs_claude_copy sleep "$t/sleeper/claude"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
n=\$(basename "\$PWD")
b=\$(printf '─%.0s' \$(seq 1 60))
box="❯ "; [ "\$n" != retry ] || box="❯ touch $t/mark"
case \$n in
  perm) cat "$root/tests/fixtures-dialog/permission.screen" ;;
  *) printf '%s\n%s\n%s\n  ⏸ manual mode on\n' "\$b" "\$box" "\$b" ;;
esac
stty -echo -icanon min 1
# child: claude has a running claude of its own in another process group, as a background claude -p is; Ctrl-Z misses it
if [ "\$n" = child ]; then set -m; "$t/sleeper/claude" 600 </dev/null >/dev/null 2>&1 & echo \$! > "$t/child.pid"; set +m; fi
# wrapped: claude runs under a wrapper process in the pane, not as the shell's own child
if [ "\$n" = wrapped ]; then "$t/cat/claude" > "$t/got.\$n"; exit; fi
exec "$t/cat/claude" > "$t/got.\$n"
EOS
chmod +x "$t/bin/claude"

# the tmux wrapper: $t/keys gets each send-keys and paste-buffer call while it exists; $t/stop-before-paste and
# $t/stop-after-paste (holding a session's name) suspend that session's claude on the next paste
rm -f "$t/bin/tmux"
cat > "$t/bin/tmux" <<EOS
#!/usr/bin/env bash
verb=""; for a in "\$@"; do case \$a in send-keys|paste-buffer) verb=\$a; break ;; esac; done
[ -z "\$verb" ] || [ ! -e "$t/keys" ] || printf '%s\n' "\$*" >> "$t/keys"
if [ "\$verb" = paste-buffer ] && [ -e "$t/stop-before-paste" ]; then
  n=\$(cat "$t/stop-before-paste"); rm -f "$t/stop-before-paste"; "$t/bin/suspend" "\$n"
fi
if [ "\$verb" = paste-buffer ] && [ -e "$t/stop-after-paste" ]; then
  n=\$(cat "$t/stop-after-paste"); rm -f "$t/stop-after-paste"; "$real_tmux" "\$@" || exit
  for _ in \$(seq 1 100); do grep -q touch "$t/got.\$n" 2>/dev/null && break; sleep 0.05; done   # poll
  "$t/bin/suspend" "\$n"; exit 0
fi
exec "$real_tmux" "\$@"
EOS
# suspend <name>: Ctrl-Z in the session's pane, then wait until its fake claude is stopped
cat > "$t/bin/suspend" <<EOS
#!/usr/bin/env bash
"$real_tmux" send-keys -t "=rs-\$1:" C-z
for _ in \$(seq 1 100); do
  ps -A -o stat= -o command= | grep -F "$t/cat/claude" | grep -q '^T' && exit 0
  sleep 0.05   # poll
done
echo "suspend: \$1's claude never stopped" >&2; exit 1
EOS
chmod +x "$t/bin/tmux" "$t/bin/suspend"

rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
up() { rs start "$1" "$1" --mode default --no-remote-control; [ "$rc" = 0 ] || bad "start $1: exit $rc: $out"; }
suspend() { "$t/bin/suspend" "$1" || bad "$1: couldn't suspend"; }
keys_on() { : > "$t/keys"; }
keys() { cat "$t/keys" 2>/dev/null; }
refused() { [ "$rc" = 5 ] && grep -q 'suspended' <<<"$out"; }
# unharmed <name>: press Enter on the shell's line ourselves; whatever a command left there would now run
unharmed() {
  rm -f "$t/keys"; tmux send-keys -t "=rs-$1:" Enter
  sleep 1   # hold: the mark must not appear; there is no state to poll for
  [ ! -e "$t/mark" ]
}
# prompted <name>: append the prompt event once the text reaches the fake claude
prompted() {
  ( for _ in $(seq 1 200); do grep -q touch "$t/got.$1" 2>/dev/null && break; sleep 0.1; done   # poll
    echo "$(date +%s) UserPromptSubmit" >> "$st/$1.events" ) &
}
# end <name>: kill the session outright; stop's own wait on a suspended claude is timed once, in the last section
end() { tmux kill-session -t "=rs-$1" 2>/dev/null; rs stop "$1"; rm -f "$t/mark" "$t/keys"; }
msg="touch $t/mark"

echo "== send to a session that has just started"
up send; prompted send
rs send send "$msg"
[ "$rc" = 0 ] && grep -q touch "$t/got.send" && ok "send works" || bad "send: exit $rc: $out"
: > "$t/got.send"

echo "== send to a suspended claude"
suspend send; keys_on
rs send send "$msg"
refused && ok "refused, exit 5, names the suspension" || bad "send: exit $rc: $out"
[ -z "$(keys)" ] && ok "no key sent" || bad "keys sent: $(keys)"
unharmed send && ok "the shell ran nothing" || bad "the shell ran the message"

echo "== fg brings send back"
rm -f "$t/mark"
tmux send-keys -t "=rs-send:" -l fg; tmux send-keys -t "=rs-send:" Enter
for _ in $(seq 1 100); do ps -A -o stat= -o command= | grep -F "$t/cat/claude" | grep -q '^T' || break; sleep 0.05; done   # poll
prompted send
rs send send "$msg"
[ "$rc" = 0 ] && grep -q touch "$t/got.send" && ok "send works after fg" || bad "send after fg: exit $rc: $out"
end send

echo "== a newer claude running in front of a suspended one"
up two; suspend two
tmux send-keys -t "=rs-two:" -l "stty -echo -icanon min 1; $t/cat/claude > $t/got.two2"; tmux send-keys -t "=rs-two:" Enter
for _ in $(seq 1 100); do [ -e "$t/got.two2" ] && break; sleep 0.05; done   # poll
( for _ in $(seq 1 200); do grep -q touch "$t/got.two2" 2>/dev/null && break; sleep 0.1; done   # poll
  echo "$(date +%s) UserPromptSubmit" >> "$st/two.events" ) &
rs send two "$msg"
[ "$rc" = 0 ] && grep -q touch "$t/got.two2" && ok "send reaches the running claude" || bad "send: exit $rc: $out"
end two

echo "== a suspended claude with a running claude child"
up child; suspend child; keys_on
rs send child "$msg"
refused && ok "refused, exit 5, names the suspension" || bad "send: exit $rc: $out"
[ -z "$(keys)" ] && ok "no key sent" || bad "keys sent: $(keys)"
unharmed child && ok "the shell ran nothing" || bad "the shell ran the message"
end child

echo "== claude under a wrapper process"
up wrapped; prompted wrapped
rs send wrapped "$msg"
[ "$rc" = 0 ] && ok "send works" || bad "send: exit $rc: $out"
suspend wrapped; keys_on
rs send wrapped "$msg"
refused && [ -z "$(keys)" ] && ok "suspended under its wrapper: refused, no key" || bad "send: exit $rc: $out"
end wrapped

echo "== suspended between send's check and the paste: the text is on the shell's line"
up before; echo before > "$t/stop-before-paste"; keys_on
rs send before "$msg"
refused && grep -q 'before the Enter; nothing was sent' <<<"$out" && ok "exit 5, suspended before the Enter, nothing was sent" || bad "send: exit $rc: $out"
grep -q 'Enter$' <<<"$(keys)" && bad "an Enter was sent: $(keys)" || ok "no Enter sent"
[ -e "$st/before.pending" ] && ok "the pending record stays" || bad "no pending record"
unharmed before && ok "the shell's line is empty" || bad "the shell ran the message"
end before

echo "== suspended after claude took the paste, before the Enter"
up after; echo after > "$t/stop-after-paste"; keys_on
rs send after "$msg"
refused && grep -q 'before the Enter; nothing was sent' <<<"$out" && ok "exit 5, suspended before the Enter, nothing was sent" || bad "send: exit $rc: $out"
grep -q 'Enter$' <<<"$(keys)" && bad "an Enter was sent: $(keys)" || ok "no Enter sent"
unharmed after && ok "the shell ran nothing" || bad "the shell ran the message"
end after

echo "== the same with a message of two lines"
up lines; echo lines > "$t/stop-before-paste"; keys_on
rs send lines "$(printf '%s\n%s' "$msg" "$msg")"
refused && grep -q 'may have reached the shell' <<<"$out" && ! grep -q 'nothing was sent' <<<"$out" && ok "exit 5, its lines may have reached the shell" || bad "send: exit $rc: $out"
grep -q 'Enter$' <<<"$(keys)" && bad "an Enter was sent: $(keys)" || ok "no Enter sent"
unharmed lines && ok "the shell's line is empty" || bad "the shell ran the message"
end lines

echo "== suspended before a start's second Enter"
touch "$st/retry.drop-enter"
( for _ in $(seq 1 200); do [ -e "$st/retry.pending" ] && break; sleep 0.05; done   # poll
  sleep 1.2   # hold: past the first Enter's check, before the retry's
  "$t/bin/suspend" retry; : > "$t/keys" ) &
rs start retry retry --mode default --no-remote-control "$msg"
wait
refused && ok "exit 5, names the suspension" || bad "start: exit $rc: $out"
grep -q 'Enter$' <<<"$(keys)" && bad "an Enter was sent: $(keys)" || ok "no Enter sent"
unharmed retry && ok "the shell ran nothing" || bad "the shell ran the prompt"
end retry

echo "== reload"
up reload; suspend reload; keys_on
rs reload reload
grep -q 'skipped (Claude is suspended)' <<<"$out" && ok "skipped (Claude is suspended)" || bad "reload: exit $rc: $out"
[ -z "$(keys)" ] && ok "no key sent" || bad "keys sent: $(keys)"
end reload

echo "== approve and deny, the status file still saying permission"
up perm
pid=$(ps -A -o pid= -o command= | awk -v c="$t/cat/claude" '$2 == c { print $1; exit }')
# at_permission: the journal and the status file of an open permission prompt; a verb that acts adds its own line
at_permission() {
  local now; now=$(date +%s)
  printf '%s SessionStart\n%s Permission\n' $((now - 20)) $((now - 10)) > "$st/perm.events"
  rs_status "$st/perm.status" permission pid="$pid" written=$((now - 5)) prompts=0
}
at_permission
rs idle perm
[ "$rc" = 2 ] && ok "idle: permission, before the Ctrl-Z" || bad "idle: exit $rc: $out"
suspend perm
# send's own check comes first: without it this would name the permission prompt
at_permission; keys_on
rs send perm "$msg"
refused && [ -z "$(keys)" ] && ok "send: names the suspension, not the prompt" || bad "send: exit $rc: $out"
for verb in approve deny; do
  at_permission; keys_on
  rs "$verb" perm
  refused && ok "$verb: refused, names the suspension" || bad "$verb: exit $rc: $out"
  [ -z "$(keys)" ] && ok "$verb: no key sent" || bad "$verb: keys sent: $(keys)"
done
end perm

echo "== a Remote Control switch"
up rc; suspend rc; keys_on
rs rc rc on
refused && ok "rc on: refused, names the suspension" || bad "rc: exit $rc: $out"
[ -z "$(keys)" ] && ok "no key sent" || bad "keys sent: $(keys)"

echo "== stop still ends it"
rm -f "$t/keys"; from=$SECONDS
rs stop rc
[ "$rc" = 0 ] && ! tmux has-session -t =rs-rc 2>/dev/null && ok "stop ends the session ($((SECONDS - from))s)" || bad "stop: exit $rc: $out"
# a ceiling that catches a hang, on a loaded host too; that stop takes the time it took before was measured, not tested here
[ $((SECONDS - from)) -le 240 ] && ok "no hang" || bad "stop took $((SECONDS - from))s"

rs_summary
