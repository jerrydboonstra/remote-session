#!/usr/bin/env bash
# functional-tmux-socket-inside.sh: remote-session means tmux's default server whatever $TMUX says. A caller inside tmux
# (a session another tool started) has $TMUX pointing at its own server, and a tmux call with no -L or -S follows it. With
# REMOTE_SESSION_TMUX_SOCKET set, a session remote-session started on the default server before the socket was set must
# still be found by idle, screen and send and so it is here: three throwaway servers,
# the caller's (outer, named by $TMUX), the configured one (t-shared) and the default one. Guards: the configured server
# wins a name both run; with no socket configured a caller inside tmux acts on its own server; a default-server session
# remote-session did not start is left alone. All servers are throwaway (TMUX_TMPDIR, its own HOME). Runs offline.
# Usage: tests/functional-tmux-socket-inside.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
t=$(cd "$(mktemp -d)" && pwd -P)
trap 'rs_tmux_end default t-shared; tmux -S "$t/outer" kill-server 2>/dev/null; rm -rf "$t"' EXIT
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET XDG_CONFIG_HOME
# rs_tmux_dir first: it drops a caller's REMOTE_SESSION_* settings, so the ones this test needs are set after it
rs_tmux_dir; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/work
mkdir -p "$HOME/.config/remote-session" "$t/work" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
cat > "$HOME/.claude.json" <<JSON
{"hasCompletedOnboarding": true, "projects": {"$t/work": {"hasTrustDialogAccepted": true}}}
JSON
rs_claude_copy sleep "$t/sleeper/claude"
rs_fake_claude "$t/bin/claude" <<EOS2
#!/usr/bin/env bash
[ "\${1:-}" = --version ] && { echo "9.9.9 (fake)"; exit; }
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/sleeper/claude" 600
EOS2
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# on <server> <name>: the named tmux session runs on that server ("" is the default one, outer is the caller's)
on() { case $1 in outer) TMUX= tmux -S "$t/outer" has-session -t "rs-$2" ;; *) TMUX= tmux ${1:+-L "$1"} has-session -t "rs-$2" ;; esac 2>/dev/null; }
up() { rs_wait_file "$HOME/.local/state/remote-session/$1.events" 5 || return 0; }

# the caller's own server, which $TMUX names from here on in each call that says so
TMUX= tmux -S "$t/outer" new-session -d -s outer -x 80 -y 20 "exec sleep 600"
pid=$(TMUX= tmux -S "$t/outer" display-message -p -t outer '#{pid}')
inside="$t/outer,$pid,0"
[ -n "$pid" ] && ok "the caller's server is up" || bad "the caller's server did not start"

echo "== a session started on the default server before the socket was set, found from inside another tmux"
rs start f sub --mode default --no-remote-control; up f
on "" f || bad "couldn't start f on the default server: exit $rc: $out"
export REMOTE_SESSION_TMUX_SOCKET=t-shared
TMUX=$inside rs idle f
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle reaches it" || bad "idle from inside tmux: exit $rc: $out"
TMUX=$inside rs screen f
[ "$rc" = 0 ] && grep -q 'manual mode on' <<<"$out" && ok "screen reads it" || bad "screen from inside tmux: exit $rc: $out"
TMUX=$inside rs send f "hello from inside"
# the fake claude logs no prompt event, so send ends 5 after its wait; what matters is that it pasted into the session ("sent"), not "is missing"
grep -qE '(^|: )sent' <<<"$out" && ! grep -q 'is missing' <<<"$out" && ok "send says it sent" || bad "send from inside tmux: exit $rc: $out"
TMUX=$inside rs screen f
grep -q 'hello from inside' <<<"$out" && ok "and the text is in the session's pane" || bad "the pane does not show the sent text: $out"
TMUX=$inside rs list
grep -qx 'f idle (default socket)' <<<"$out" && ok "list marks it (default socket)" || bad "list from inside tmux: $out"
rs stop f

echo "== a session of the same name on the configured server wins"
unset REMOTE_SESSION_TMUX_SOCKET
rs start g2 sub --mode default --no-remote-control; up g2   # a second one, so the default server holds rs-g2 too
on "" g2 || bad "couldn't start g2 on the default server: exit $rc: $out"
export REMOTE_SESSION_TMUX_SOCKET=t-shared
TMUX= tmux -L t-shared new-session -d -s rs-g2 "printf 'ON-THE-NAMED-SERVER\n'; exec $t/sleeper/claude 600"
rs_wait_pane -L t-shared rs-g2 ON-THE-NAMED-SERVER
TMUX=$inside rs screen g2
grep -q ON-THE-NAMED-SERVER <<<"$out" && ok "screen reads the configured server's rs-g2, not the default one's" || bad "same name: exit $rc: $out"
TMUX= tmux -L t-shared kill-session -t =rs-g2 2>/dev/null; unset REMOTE_SESSION_TMUX_SOCKET; rs stop g2

echo "== with no socket configured a caller inside tmux acts on its own server"
rs start h sub --mode default --no-remote-control; up h
rs idle h
[ "$out" = idle ] && ok "outside tmux, idle finds it on the default server" || bad "outside tmux: exit $rc: $out"
TMUX=$inside rs idle h
[ "$out" = missing ] && ok "inside another tmux, with nothing configured, the caller's own server is asked, which has no rs-h (as before)" \
  || bad "inside, nothing configured: exit $rc: $out"
rs stop h

echo "== reload --all: the default server's pass, only when a socket is configured"
rs start r sub --mode default --no-remote-control; up r   # on the default server, nothing configured
export REMOTE_SESSION_TMUX_SOCKET=t-shared
TMUX= tmux -L t-shared new-session -d -s keep "exec $t/sleeper/claude 600"   # the configured server has a session of its own
TMUX=$inside rs reload --all
grep -q '^r: ' <<<"$out" && ok "with a socket configured the \"\" pass reaches the default server's pane of r from inside another tmux" || bad "reload --all, configured: exit $rc: $out"
unset REMOTE_SESSION_TMUX_SOCKET
TMUX=$inside rs reload --all
! grep -q '^r: ' <<<"$out" && ok "with none configured it is the caller's own server, which has no r (as before)" || bad "reload --all, none configured: exit $rc: $out"
TMUX= tmux -L t-shared kill-session -t =keep 2>/dev/null

echo "== a host that is not local: the command acts here when the session runs on this machine's default server"
export REMOTE_SESSION_TMUX_SOCKET=t-shared
echo fake-host > "$HOME/.config/remote-session/host"
out=$(TMUX=$inside env -u REMOTE_SESSION_HOST "$here/remote-session" idle r 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q 'runs on this machine' <<<"$out" && [ "$(tail -1 <<<"$out")" = idle ] \
  && ok "here_first finds it on the default server from inside another tmux, and idle answers" || bad "here_first: exit $rc: $out"
rm "$HOME/.config/remote-session/host"; unset REMOTE_SESSION_TMUX_SOCKET
rs stop r

echo "== a session on the default server that remote-session did not start is left alone"
export REMOTE_SESSION_TMUX_SOCKET=t-shared
TMUX= tmux new-session -d -s rs-owner "exec $t/sleeper/claude 600"
TMUX=$inside rs idle owner
[ "$out" = missing ] && ok "idle says missing: no events file, no scrub" || bad "owner's session: exit $rc: $out"
TMUX=$inside rs stop owner
on "" owner && ok "stop leaves the owner's rs-owner running" || bad "owner's stop: exit $rc: $out"
# an events file of ours with a hand-started session of that name, which has no scrub in its pane: left alone too
: > "$HOME/.local/state/remote-session/owner2.events"
TMUX= tmux new-session -d -s rs-owner2 "exec $t/sleeper/claude 600"
TMUX=$inside rs idle owner2
[ "$out" = missing ] && ok "an events file with no scrub in the pane: still missing" || bad "events file, no scrub: exit $rc: $out"
rs_summary
