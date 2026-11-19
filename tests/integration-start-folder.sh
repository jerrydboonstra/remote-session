#!/usr/bin/env bash
# integration-start-folder.sh: a start's pane runs in its start folder even when the tmux server's own folder was deleted (a
# pane can come up there despite new-session -c), and a start folder that's gone by the time the pane starts is
# refused at once, saying so, instead of a 60-second wait. A fake claude records its folder in a throwaway tmux
# server (TMUX_TMPDIR, its own HOME) and a fake ssh runs the host-side script here.
# Runs offline. Usage: tests/integration-start-folder.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
t=$(cd "$(mktemp -d)" && pwd -P); trap 'cd /; rs_tmux_end; rm -rf "$t"' EXIT
# rs_tmux_dir first: it drops a caller's REMOTE_SESSION_* settings, so the ones this test needs are set after it
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET
rs_tmux_dir; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
# the session's login shell (bash -l) must still find the fake claude
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
real_tmux=$(command -v tmux)

rs_fake_ssh
# a fake tmux, its own file ahead of the real one: while $t/delete-start-folder exists, a new-session removes the folder it
# was asked to start in (a start folder deleted after start made it), then runs the real tmux. A fake claude: as a session it records the folder it runs in, logs SessionStart and draws a prompt and a mode line
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  *) pwd -P > "$t/pwd"
     # with \$t/say-deleted present, refuse the way claude does in a deleted folder
     [ -e "$t/say-deleted" ] && { echo "Error: The current working directory was deleted"; exec sleep 600; }
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
cat > "$t/bin/tmux" <<EOS
#!/usr/bin/env bash
if [ -e "$t/delete-start-folder" ]; then
  args=("\$@"); for i in "\${!args[@]}"; do
    [ "\${args[i]}" = new-session ] && for j in "\${!args[@]}"; do [ "\${args[j]}" = -c ] && rm -rf "\${args[j+1]}"; done
  done
fi
exec "$real_tmux" "\$@"
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude" "$t/bin/tmux"
rs() { "$here/remote-session" "$@" 2>&1; }

echo "== a tmux server whose own folder was deleted"
mkdir -p "$t/doomed" && (cd "$t/doomed" && tmux new-session -d -s keeper "sleep 600") && rm -rf "$t/doomed"
tmux has-session -t keeper 2>/dev/null || bad "couldn't start the keeper server"
out=$(rs start fromgone run --mode default --no-remote-control); rc=$?
[ "$rc" = 0 ] && [ "$(cat "$t/pwd" 2>/dev/null)" = "$HOME/runs/run" ] \
  && ok "the session runs in its start folder, not the server's deleted one" \
  || bad "deleted server folder: exit $rc, ran in '$(cat "$t/pwd" 2>/dev/null)': $out"
rs stop fromgone >/dev/null

echo "== a start folder gone before the pane starts"
rm -f "$t/pwd"; touch "$t/delete-start-folder"
start=$(date +%s)
out=$(rs start gone run2 --mode default --no-remote-control); rc=$?
took=$(( $(date +%s) - start )); rm -f "$t/delete-start-folder"
[ "$rc" = 5 ] && grep -q "the start folder $HOME/runs/run2 is gone; nothing was started" <<<"$out" && [ ! -f "$t/pwd" ] \
  && ! tmux has-session -t rs-gone 2>/dev/null && [ "$took" -lt 20 ] \
  && ok "refused at once (5, ${took}s), saying the folder is gone, and nothing runs" \
  || { bad "gone folder: exit $rc in ${took}s: $out"; rs stop gone >/dev/null; }

echo "== a shell that still reports a deleted folder"
rm -f "$t/pwd"; touch "$t/say-deleted"
start=$(date +%s)
out=$(rs start delcwd run3 --mode default --no-remote-control); rc=$?
took=$(( $(date +%s) - start )); rm -f "$t/say-deleted"
[ "$rc" = 5 ] && grep -q "the session's shell came up in a deleted folder, not $HOME/runs/run3; nothing was started" <<<"$out" \
  && ! tmux has-session -t rs-delcwd 2>/dev/null && [ "$took" -lt 20 ] \
  && ok "refused at once (5, ${took}s), saying the shell is in a deleted folder, and stopped" \
  || { bad "deleted cwd: exit $rc in ${took}s: $out"; rs stop delcwd >/dev/null; }

rs_summary
