#!/usr/bin/env bash
# integration-live-refuse-socket.sh: tests/live.sh refuses (exit 2, one line, before it touches claude or tmux) when the caller has
# REMOTE_SESSION_TMUX_SOCKET set, unless RS_LIVE_ALLOW_SOCKET=1 or RS_LIVE_DEFAULT_SERVER=1 says otherwise. The fake claude
# marks that live.sh got past the refusal and then blocks, so live.sh stops inside `claude --version`, before its first
# tmux or remote-session call; the test ends it by signalling its process group. A fake tmux records every call, and the
# test asserts it recorded none. Runs offline and starts no session. Usage: tests/integration-live-refuse-socket.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")" && pwd)
rs_tmpdir
mkdir -p "$t/bin" "$t/home"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
touch "$t/passed-check"; exec sleep 60
EOS
cat > "$t/bin/tmux" <<EOS
#!/usr/bin/env bash
echo "\$*" >> "$t/tmux-calls"
EOS
chmod +x "$t/bin/claude" "$t/bin/tmux"
export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
unset RS_LIVE_ALLOW_SOCKET RS_LIVE_DEFAULT_SERVER REMOTE_SESSION_TMUX_SOCKET TMUX
# run_live <env assignment>...: starts live.sh with them in a process group of its own and waits until it exits or reaches
# the fake claude, then stops the whole group (the blocked sleep goes with it). Sets rc to its exit code, or "blocked"
# when it reached claude and was stopped, and out to what it printed. Bounded, so a live.sh with no guard can't run on
run_live() {
  rm -f "$t/passed-check"; set -m; env "$@" bash "$here/live.sh" >"$t/out" 2>&1 & local pid=$! i; set +m
  rc=blocked
  for i in $(seq 1 100); do
    [ -e "$t/passed-check" ] && break
    kill -0 "$pid" 2>/dev/null || { wait "$pid"; rc=$?; break; }
    sleep 0.1   # poll
  done
  kill -TERM -- "-$pid" 2>/dev/null; wait "$pid" 2>/dev/null; out=$(cat "$t/out")
}
run_live REMOTE_SESSION_TMUX_SOCKET=shared
[ "$rc" = 2 ] && [ ! -e "$t/passed-check" ] && [ "$(wc -l <<<"$out")" -eq 1 ] && grep -q "REMOTE_SESSION_TMUX_SOCKET=shared is set" <<<"$out" && ok "a caller's socket is refused: exit 2, one line, claude never run" || bad "refuse: $rc $out"
run_live REMOTE_SESSION_TMUX_SOCKET=t-live RS_LIVE_ALLOW_SOCKET=1
[ "$rc" = blocked ] && ok "RS_LIVE_ALLOW_SOCKET=1 lets it run on the caller's socket" || bad "allow: $rc $out"
run_live REMOTE_SESSION_TMUX_SOCKET=shared RS_LIVE_DEFAULT_SERVER=1
[ "$rc" = blocked ] && ok "RS_LIVE_DEFAULT_SERVER=1 still runs on the default server" || bad "default: $rc $out"
run_live A_UNRELATED=1
[ "$rc" = blocked ] && ok "no socket set: it runs on a server of its own" || bad "own: $rc $out"
[ ! -s "$t/tmux-calls" ] && ok "no tmux call was made in any case" || bad "tmux was called: $(cat "$t/tmux-calls")"
echo; echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
