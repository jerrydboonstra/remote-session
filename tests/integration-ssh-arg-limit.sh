#!/usr/bin/env bash
# integration-ssh-arg-limit.sh: a prompt past Linux's 128 KB cap on one argument (MAX_ARG_STRLEN) reaches claude whole, through
# send and through start's prompt, over ssh and in local mode. remote() sends the arguments on stdin, ahead of the
# script, so none rides in a command line. The fake ssh refuses any argument over 128 KB, as execve would (on Linux
# the kernel refuses it too, before ssh runs), and runs
# the host-side script here; a fake claude (a copy of cat, named as claude's binary is) writes what it's given to a
# file, in a throwaway tmux server. Runs offline, on Linux or a Mac. Usage: tests/integration-ssh-arg-limit.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH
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
# the fake ssh: refuses any single argument over 128 KB (Linux's limit, which the real remote shell enforces on the
# command line it is handed), then runs the command here, as sshd would hand it to the user's shell
cat > "$t/bin/ssh" <<'EOS'
#!/usr/bin/env bash
for a in "$@"; do [ "${#a}" -le 131072 ] || { echo "ssh: Argument list too long (${#a} bytes)" >&2; exit 255; }; done
exec bash -c "${@: -1}"
EOS
chmod +x "$t/bin/ssh"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
busy() { echo "$(date +%s) PreToolUse" >> "$HOME/.local/state/remote-session/$1.events"; }
got() { local i; for i in $(seq 1 80); do [ "$(cat "$t/got.$1" 2>/dev/null)" = "$2" ] && return 0; sleep 0.25; done; return 1; }   # poll

# 3,200 lines of 64 characters: about 205 KB, past the 128 KB cap; and a quote and a dollar sign for the shell to mangle
long=$(for i in $(seq -w 1 3200); do printf 'line %s of a long brief, %s\n' "$i" "padded out to seventy characters...."; done)
long+=$'\nit'"'"'s a "quoted" $HOME `end`'
[ "${#long}" -gt 140000 ] || { echo "the text is only ${#long} bytes"; exit 2; }

for h in fake-host local; do
  export REMOTE_SESSION_HOST=$h
  echo "== host $h: send"
  rs start "snd$h" snd --mode default --no-remote-control
  [ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
  busy "snd$h"
  rs send "snd$h" - <<<"$long"
  [ "$rc" = 0 ] && ok "a ${#long}-byte send goes through" || bad "send: exit $rc: $out"
  got snd "$long" && ok "and claude reads all of it" \
    || bad "claude read $(wc -c < "$t/got.snd" 2>/dev/null || echo 0) bytes; it ends: $(tail -c 80 "$t/got.snd" 2>/dev/null)"
  echo "$(date +%s) Stop" >> "$HOME/.local/state/remote-session/snd$h.events"
  rs stop "snd$h"; rm -f "$t/got.snd"

  echo "== host $h: start's prompt"
  ( got pr "$long" && echo "$(date +%s) UserPromptSubmit" >> "$HOME/.local/state/remote-session/pr$h.events" ) &
  rs start "pr$h" pr --mode default --no-remote-control - <<<"$long"
  wait
  [ "$rc" = 0 ] && grep -q 'sent the prompt' <<<"$out" && ok "a ${#long}-byte start prompt goes through" || bad "start: exit $rc: $out"
  [ "$(cat "$t/got.pr" 2>/dev/null)" = "$long" ] && ok "and claude reads all of it" || bad "claude read $(wc -c < "$t/got.pr" 2>/dev/null || echo 0) bytes"
  rs stop "pr$h"; rm -f "$t/got.pr"
done

rs_summary
