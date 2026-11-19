#!/usr/bin/env bash
# functional-tmux-socket.sh: REMOTE_SESSION_TMUX_SOCKET (else the tmux-socket file beside host) puts every session on that named
# tmux server (tmux -L), locally and over ssh, and leaves the default server alone: stop never touches a same-named
# session there, and list doesn't show it. A session of ours started before the socket was set is still found on the
# default server (idle, screen, stop, list's mark), and start refuses its name; an owner's same-named one is left alone. Unset, sessions run on the default server as before. All servers are
# throwaway (TMUX_TMPDIR, its own HOME); a fake ssh runs the host-side script here. Runs offline, on Linux or a Mac.
# Usage: tests/functional-tmux-socket.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
t=$(cd "$(mktemp -d)" && pwd -P)
trap 'rs_tmux_end default t-shared f-sock; rm -rf "$t"' EXIT
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET XDG_CONFIG_HOME
# rs_tmux_dir first: it drops a caller's REMOTE_SESSION_* settings, so the ones this test needs are set after it
rs_tmux_dir; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/work
mkdir -p "$HOME/.config/remote-session" "$t/work" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
cat > "$HOME/.claude.json" <<JSON
{"hasCompletedOnboarding": true, "projects": {"$t/work": {"hasTrustDialogAccepted": true}}}
JSON

# a fake ssh: runs its last argument (the "bash -s -- ..." line) here, with the script on stdin
printf '#!/usr/bin/env bash\nexec bash -c "${@: -1}"\n' > "$t/bin/ssh"
# a fake claude, as in functional-local-mode.sh: a copy of sleep named claude (see rs_claude_copy)
rs_claude_copy sleep "$t/sleeper/claude"
rs_fake_claude "$t/bin/claude" <<EOS2
#!/usr/bin/env bash
[ "\${1:-}" = --version ] && { echo "9.9.9 (fake)"; exit; }
env > "$t/env"
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/sleeper/claude" 600
EOS2
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
on() { tmux ${1:+-L "$1"} has-session -t "rs-$2" 2>/dev/null; }
# a timeout is counted as a failure by rs_wait_file; the callers carry on, as they did when this loop ended silently
up() { rs_wait_file "$HOME/.local/state/remote-session/$1.events" 5 || return 0; }

echo "== a named socket, beside a same-named session on the default server"
tmux new-session -d -s rs-a "exec $t/sleeper/claude 600"
export REMOTE_SESSION_TMUX_SOCKET=t-shared
rs start a sub --mode default --no-remote-control; up a
[ "$rc" = 0 ] && on t-shared a && ok "start puts it on the named server" || bad "start: exit $rc: $out"
rs idle a
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle finds it there" || bad "idle: exit $rc: $out"
rs screen a
[ "$rc" = 0 ] && grep -q 'manual mode on' <<<"$out" && ok "screen reads it there" || bad "screen: exit $rc: $out"
rs list
[ "$out" = "a idle" ] && ok "list shows that server's sessions only" || bad "list: $out"
rs stop a
! on t-shared a && on "" a && ok "stop ends it there and leaves the default server's rs-a running" \
  || bad "stop: exit $rc: $out; named $(on t-shared a && echo up || echo gone), default $(on "" a && echo up || echo gone)"

echo "== the tmux-socket file, and the variable over it"
unset REMOTE_SESSION_TMUX_SOCKET; echo f-sock > "$HOME/.config/remote-session/tmux-socket"
rs start b sub --mode default --no-remote-control; up b
[ "$rc" = 0 ] && on f-sock b && ok "the file names the server" || bad "file: exit $rc: $out"
rs stop b
REMOTE_SESSION_TMUX_SOCKET=t-shared rs start c sub --mode default --no-remote-control; up c
[ "$rc" = 0 ] && on t-shared c && ! on f-sock c && ok "the variable wins over the file" || bad "variable over file: exit $rc: $out"
REMOTE_SESSION_TMUX_SOCKET=t-shared rs stop c
rm "$HOME/.config/remote-session/tmux-socket"
REMOTE_SESSION_TMUX_SOCKET=$t/sock rs list
[ "$rc" = 64 ] && grep -q 'the tmux socket is a name, not a path' <<<"$out" && ok "a path is refused (64)" || bad "path: exit $rc: $out"

echo "== over ssh"
# a host whose tmux server was started from a Claude session: its variables stay out of the new claude
tmux -L t-shared set-environment -g CLAUDE_CODE_SESSION_ID server; tmux -L t-shared set-environment -g CLAUDECODE 1
REMOTE_SESSION_HOST=fake-host REMOTE_SESSION_TMUX_SOCKET=t-shared rs start d sub --mode default --no-remote-control; up d
[ "$rc" = 0 ] && on t-shared d && ok "the name reaches the host as an argument" || bad "ssh start: exit $rc: $out"
grep -qE '^(CLAUDECODE|CLAUDE_CODE_SESSION_ID)=' "$t/env" && bad "the server's Claude variables reached claude over ssh" || ok "the server's Claude variables don't reach claude"
REMOTE_SESSION_HOST=fake-host REMOTE_SESSION_TMUX_SOCKET=t-shared rs stop d

echo "== a session started before the socket was set"
unset REMOTE_SESSION_TMUX_SOCKET
rs start f sub --mode default --no-remote-control; up f
on "" f || bad "couldn't start f on the default server: exit $rc: $out"
tmux new-session -d -s rs-g "exec $t/sleeper/claude 600"   # the owner's, never started by remote-session
export REMOTE_SESSION_TMUX_SOCKET=t-shared
rs idle f
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle finds ours on the default server" || bad "fallback idle: exit $rc: $out"
rs screen f
[ "$rc" = 0 ] && grep -q 'manual mode on' <<<"$out" && ok "screen reads it there" || bad "fallback screen: exit $rc: $out"
rs list
grep -qx 'f idle (default socket)' <<<"$out" && ! grep -qE '^(g|a) ' <<<"$out" \
  && ok "list marks it, and leaves out the owner's rs-g, and rs-a, whose name we last used on the named server" || bad "fallback list: $out"
rs stop a
on "" a && ok "stop leaves the owner's rs-a running, though an events file of ours has its name" || bad "owner's rs-a: exit $rc: $out"
rs start f sub --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q "already running, on tmux's default server" <<<"$out" && ! on t-shared f && ok "start refuses the name (5) and starts nothing on the named server" || bad "fallback start: exit $rc: $out"
rs idle g
[ "$out" = missing ] && ok "idle says the owner's same-named session is missing" || bad "owner's idle: exit $rc: $out"
rs stop g
on "" g && ok "stop leaves the owner's rs-g running" || bad "owner's stop: exit $rc: $out"
rs stop f
[ "$rc" = 0 ] && ! on "" f && ok "stop ends ours on the default server" || bad "fallback stop: exit $rc: $out"
tmux kill-session -t rs-g
unset REMOTE_SESSION_TMUX_SOCKET

echo "== unset"
tmux kill-session -t rs-a
rs start e sub --mode default --no-remote-control; up e
[ "$rc" = 0 ] && on "" e && ok "sessions run on the default server, as before" || bad "unset: exit $rc: $out"
rs stop e
rs_summary
