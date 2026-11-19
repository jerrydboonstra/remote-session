#!/usr/bin/env bash
# integration-long-send.sh: a prompt longer than tmux takes as one command's argument (70 KB here) reaches claude whole, through
# send and through start's prompt, and stop's /exit still goes the same way. A fake claude (a copy of cat, named as
# claude's binary is) writes what it's given to a file, in a throwaway tmux server in local mode. Runs offline, on
# Linux or a Mac. Usage: tests/integration-long-send.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (tmux names the pane's command from the program running): macOS kills a
# copy of its own signed cat, so there it takes Homebrew's gcat; Ubuntu's uutils cat runs only under its own name, so
# there it takes gnucat
rs_claude_copy cat "$t/cat/claude"
# the fake claude: logs the SessionStart event the hooks would, draws a prompt, then copies its input to got.<dir>
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/cat/claude" > "$t/got.\$(basename "\$PWD")"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# busy <name>: the hook log says a tool is running, so a send queues at once instead of waiting for a prompt event
busy() { echo "$(date +%s) PreToolUse" >> "$HOME/.local/state/remote-session/$1.events"; }
# got <dir> <text>: wait for the fake claude to have read <text> and the Enter after it
got() { local i; for i in $(seq 1 80); do [ "$(cat "$t/got.$1" 2>/dev/null)" = "$2" ] && return 0; sleep 0.25; done; return 1; }   # poll

# 1,100 lines of 64 characters: far over tmux's limit on one command, as a long brief is
long=$(for i in $(seq -w 1 1100); do printf 'line %s of a long brief, %s\n' "$i" "padded out to seventy characters...."; done)
long+="the end"
[ "${#long}" -gt 65536 ] || { echo "the text is only ${#long} bytes"; exit 2; }

echo "== send"
rs start snd snd --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
busy snd
rs send snd - <<<"$long"
[ "$rc" = 0 ] && ! grep -q 'command too long' <<<"$out" && ok "a ${#long}-byte send goes through" || bad "send: exit $rc: $out"
got snd "$long" && ok "and claude reads all of it" \
  || bad "claude read $(wc -c < "$t/got.snd" 2>/dev/null || echo 0) bytes; it ends: $(tail -c 80 "$t/got.snd" 2>/dev/null)"
# idle again (a Stop event), so stop sends /exit rather than Ctrl-C; this claude ignores it and stop kills it
echo "$(date +%s) Stop" >> "$HOME/.local/state/remote-session/snd.events"
rs stop snd
[ "$rc" = 0 ] && [ "$(tail -1 "$t/got.snd")" = /exit ] && ok "stop's /exit goes the same way" \
  || bad "stop: exit $rc: $out; claude's last line: $(tail -1 "$t/got.snd")"

echo "== start's prompt"
# start pastes its prompt once claude is at its prompt; this fake fires no UserPromptSubmit, so start waits for one,
# which a watcher writes when the text has arrived
( got pr "$long" && echo "$(date +%s) UserPromptSubmit" >> "$HOME/.local/state/remote-session/pr.events" ) &
rs start pr pr --mode default --no-remote-control - <<<"$long"
wait
[ "$rc" = 0 ] && grep -q 'sent the prompt' <<<"$out" && ok "a ${#long}-byte start prompt goes through" || bad "start: exit $rc: $out"
[ "$(cat "$t/got.pr" 2>/dev/null)" = "$long" ] && ok "and claude reads all of it" || bad "claude read $(wc -c < "$t/got.pr" 2>/dev/null || echo 0) bytes"
rs stop pr

echo "== a text tmux won't take fails the send"
rs start ref ref --mode default --no-remote-control
busy ref
# a tmux on PATH that refuses load-buffer and passes everything else to the real one
real=$(command -v tmux)
printf '#!/usr/bin/env bash\nfor a in "$@"; do [ "$a" = load-buffer ] && { echo "refused" >&2; exit 1; }; done\nexec %q "$@"\n' \
  "$real" > "$t/bin/tmux"; chmod +x "$t/bin/tmux"
rs send ref "hello"
rm -f "$t/bin/tmux"
[ "$rc" = 5 ] && grep -q "tmux couldn't take the text into a buffer" <<<"$out" && ok "a refused load fails the send (5)" \
  || bad "refused load: exit $rc: $out"
rs stop ref

rs_summary
