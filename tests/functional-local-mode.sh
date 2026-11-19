#!/usr/bin/env bash
# functional-local-mode.sh: REMOTE_SESSION_HOST=local runs sessions on this machine with no ssh, the same commands and exit
# codes: start, idle and stop across a session's life, the trust it records, its settings and its exit. Which folders
# a start may trust, and preflight's trust check, one command at a time, are integration-local-trust.sh. A fake claude runs in a throwaway tmux server (TMUX_TMPDIR, its own
# HOME); a fake ssh fails the test if anything calls it. Runs offline, on Linux or a Mac.
# Usage: tests/functional-local-mode.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
export REMOTE_SESSION_RUNS=$t/work
mkdir -p "$HOME/runs" "$t/work" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
cat > "$HOME/.claude.json" <<JSON
{"hasCompletedOnboarding": true, "projects": {"$t/work": {"hasTrustDialogAccepted": true}, "$t/work/sub": {"hasTrustDialogAccepted": false}}}
JSON

printf '#!/usr/bin/env bash\necho "ssh $*" >> %q\nexit 255\n' "$t/ssh-called" > "$t/bin/ssh"
# a fake claude: records its arguments and directory, logs the SessionStart event the hooks would, draws a prompt and
# waits in a copy of sleep named as claude's binary is ($FAKE_NAME), since tmux names the pane's command from the
# program running (see rs_claude_copy)
rs_claude_copy sleep "$t/sleeper/claude" "$t/sleeper/9.9.9" "$t/sleeper/try"
rs_fake_claude "$t/bin/claude" <<EOS2
#!/usr/bin/env bash
# preflight's calls: --version, auth status, -p
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
{ pwd; printf '%s\n' "\$@"; } > "$t/args"
env > "$t/env"
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/sleeper/\${FAKE_NAME:-claude}" 600
EOS2
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }

# the caller is a Claude session, and so was whoever started the tmux server: neither's variables may reach claude
export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=caller CLAUDE_CODE_MESSAGING_TOKEN=caller-token ANTHROPIC_BASE_URL=http://caller
tmux new-session -d -s keep "exec $t/sleeper/try 600"
tmux set-environment -g CLAUDE_CODE_HOST_SESSION_ID server
# the server was started here, so it holds this call's REMOTE_SESSION_HOST=local and REMOTE_SESSION_RUNS, which describe
# the launcher call, not the session, so neither may reach claude. A launcher's socket rides along the same way, and stays:
# the session does run on that server
tmux set-environment -g REMOTE_SESSION_TMUX_SOCKET shared
echo "export CLAUDE_CODE_FROM_PROFILE=kept" >> "$HOME/.bash_profile"
echo "== start, idle, stop on this machine"
rs start loc sub --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args" 2>/dev/null)" = "$t/work/sub" ] && ok "start runs claude here, in \$REMOTE_SESSION_RUNS/<dir>" \
  || bad "start: exit $rc: $out; args: $(tr '\n' ' ' 2>/dev/null < "$t/args")"
rs_wait_file "$HOME/.local/state/remote-session/loc.events" 5
# a folder Claude Code has recorded as untrusted (it writes false for every folder it opens) overrides the trust on
# $REMOTE_SESSION_RUNS, so the real claude stops at the trust prompt; start must record trust for the folder itself
python3 -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1]))["projects"][sys.argv[2]].get("hasTrustDialogAccepted") else 1)' \
  "$HOME/.claude.json" "$t/work/sub" && ok "start records folder trust for its own folder, over a recorded false" \
  || bad "start left $t/work/sub untrusted"
rs idle loc
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle reads the hook log: idle (0)" || bad "idle: exit $rc: $out"
leak=$(grep -E '^(CLAUDECODE|CLAUDE_CODE_SESSION_ID|CLAUDE_CODE_MESSAGING_TOKEN|CLAUDE_CODE_HOST_SESSION_ID|ANTHROPIC_BASE_URL)=' "$t/env" 2>/dev/null | cut -d= -f1 | tr '\n' ' ')
[ -s "$t/env" ] && [ -z "$leak" ] && ok "claude sees none of the caller's or the tmux server's Claude variables" || bad "they reached claude: ${leak:-no env recorded}"
rsleak=$(grep -E '^REMOTE_SESSION_(HOST|RUNS)=' "$t/env" 2>/dev/null | cut -d= -f1 | tr '\n' ' ')
[ -s "$t/env" ] && [ -z "$rsleak" ] && ok "claude sees neither of the launcher's REMOTE_SESSION_HOST and _RUNS" || bad "they reached claude: ${rsleak:-no env recorded}"
grep -qx 'REMOTE_SESSION_TMUX_SOCKET=shared' "$t/env" && ok "the server's REMOTE_SESSION_TMUX_SOCKET still reaches the session" || bad "the socket was scrubbed too"
grep -qx 'CLAUDE_CODE_FROM_PROFILE=kept' "$t/env" && ok "one the login profile sets is still there" || bad "the profile's variable is gone"
rs list
grep -q '^loc idle$' <<<"$out" && ok "list shows it" || bad "list: $out"
rs stop loc
echo "== --allow puts each rule in the session's own settings file"
rs start alw sub --mode default --allow 'Bash(echo *)' --allow Read
rules=$(python3 -c 'import json, sys; print("|".join(json.load(open(sys.argv[1]))["permissions"]["allow"]))' "$HOME/.local/state/remote-session/alw.settings.json" 2>&1)
[ "$rc" = 0 ] && [ "$rules" = 'Bash(echo *)|Read' ] && ok "both rules, in order, in alw.settings.json" || bad "start: exit $rc; rules: $rules"
rs stop alw
rs idle loc
[ "$rc" = 4 ] && [ "$out" = missing ] && ok "after stop: missing (4)" || bad "idle after stop: exit $rc: $out"
FAKE_NAME=9.9.9 rs start ver sub --mode default --no-remote-control
rs_wait_file "$HOME/.local/state/remote-session/ver.events" 5
rs idle ver
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "claude as the native installer names it (a version) reads idle, not exited" \
  || bad "version-named claude: exit $rc: $out"
rs stop ver
rs idle ver
[ "$rc" = 4 ] && [ "$out" = missing ] && ok "after stop: missing (4)" || bad "idle after stop: exit $rc: $out"

echo "== exited means the claude process is gone, not that the pane's foreground name looks off"
rs start alive sub --mode default --no-remote-control
rs_wait_file "$HOME/.local/state/remote-session/alive.events" 5
# a tmux on PATH that reports the pane's program as "tmux" or a shell, as it can around a launch, and passes everything else on
real=$(command -v tmux)
for fg in tmux bash; do
  printf '#!/usr/bin/env bash\ncase "$*" in *pane_current_command*) echo %s; exit 0 ;; esac\nexec %q "$@"\n' "$fg" "$real" > "$t/bin/tmux"; chmod +x "$t/bin/tmux"
  rs idle alive
  rm -f "$t/bin/tmux"
  [ "$rc" = 0 ] && [ "$out" = idle ] && ok "a pane whose foreground reads as '$fg' while claude runs is idle, not exited" \
    || bad "claude running, foreground misread as $fg: exit $rc: $out"
done
# claude really gone: the pane keeps its shell, so the session is still there
pkill -f "$t/sleeper/claude 600"
for i in $(seq 1 20); do pgrep -f "$t/sleeper/claude 600" >/dev/null || break; sleep 0.25; done   # poll
rs idle alive
[ "$rc" = 3 ] && [ "$out" = exited ] && ok "claude gone from the pane reads exited (3)" || bad "claude killed: exit $rc: $out"
rs stop alive

[ ! -e "$t/ssh-called" ] && ok "nothing called ssh" || bad "ssh was called: $(cat "$t/ssh-called")"
rs_summary
