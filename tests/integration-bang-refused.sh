#!/usr/bin/env bash
# integration-bang-refused.sh: send and start refuse text whose first visible character is !, which Claude Code takes as
# its shell prefix: exit 64 and nothing typed. A ! later in the text, and a leading /, still go through. A fake claude (a
# copy of cat under claude's name) writes what it's given to a file, in a throwaway tmux server in local mode. Runs
# offline, on Linux or a Mac. Usage: tests/integration-bang-refused.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_claude_copy cat "$t/cat/claude"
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
refused() { [ "$rc" = 64 ] && grep -q 'may not start with "!"' <<<"$out"; }

. "$(dirname "$0")/lib/bang-prefixes.sh"
bang="!touch $t/marker"
echo "== send"
rs start snd snd --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
for loc in "${bang_locales[@]}"; do
  for lead in "${bang_prefixes[@]}"; do
    text=$lead$bang
    busy snd
    out=$(LC_ALL=$loc "$here/remote-session" send snd "$text" 2>&1); rc=$?
    refused && ok "send refuses $(printf %q "$lead")! under $loc" || bad "send prefix: exit $rc: $out"
    busy snd
    out=$(LC_ALL=$loc "$here/remote-session" send snd - <<<"$text" 2>&1); rc=$?
    refused && ok "send - refuses $(printf %q "$lead")! under $loc" || bad "send - prefix: exit $rc: $out"
  done
done
busy snd
rs send snd "say hello! and stop"
[ "$rc" = 0 ] && ok "a ! later in the text goes through" || bad "later !: exit $rc: $out"
# the first thing claude reads is this text, so none of the refused ones was typed
got snd "say hello! and stop" && ok "and nothing refused was typed" || bad "claude read: $(cat -v "$t/got.snd" 2>/dev/null | head -5)"
busy snd
rs send snd /compact
[ "$rc" = 0 ] && got snd $'say hello! and stop\n/compact' && ok "a leading / goes through" || bad "/compact: exit $rc: $out"
echo "$(date +%s) Stop" >> "$HOME/.local/state/remote-session/snd.events"
rs stop snd

echo "== start"
rs start st1 st1 --mode default --no-remote-control "$bang"
refused && ok "start refuses a leading !" || bad "start: exit $rc: $out"
rs start st2 st2 --mode default --no-remote-control - <<<"   $bang"
refused && ok "start - refuses a ! after spaces" || bad "start -: exit $rc: $out"
rs list
! grep -qE 'st1|st2' <<<"$out" && [ ! -e "$t/got.st1" ] && [ ! -e "$t/got.st2" ] && ok "and starts nothing" \
  || bad "something started: $out"
rs stop st1; rs stop st2
# The caller's start guards, including Codex, before transport. The fake ssh records
# any text allowed through, so a regression never starts a real provider process.
mkdir -p "$t/caller-bin"
printf '%s\n' '#!/usr/bin/env bash' 'cat > "$SENT"' > "$t/caller-bin/ssh"
chmod +x "$t/caller-bin/ssh"
export PATH=$t/caller-bin:$PATH REMOTE_SESSION_HOST=fake-host SENT=$t/sent
for loc in "${bang_locales[@]}"; do
  for cli in claude codex; do
    for lead in "${bang_prefixes[@]}"; do
      for input in argument stdin; do
        rm -f "$SENT"
        if [ "$input" = stdin ]; then
          out=$(LC_ALL=$loc "$here/remote-session" start n n --mode default --cli "$cli" - <<<"$lead$bang" 2>&1); rc=$?
        else
          out=$(LC_ALL=$loc "$here/remote-session" start n n --mode default --cli "$cli" "$lead$bang" 2>&1); rc=$?
        fi
        expected='remote-session: the prompt may not start with "!": Claude Code runs a line that starts with ! as a shell command on the host'
        [ "$cli" != codex ] || expected='remote-session: Codex prompt may not start with / or !'
        [ "$rc" = 64 ] && [ "$out" = "$expected" ] && [ ! -e "$SENT" ] \
          && ok "$cli start $input refuses $(printf %q "$lead")! under $loc before transport" || bad "$cli start $input prefix: exit $rc: $out"
      done
    done
    for text in 'hello!' $'\xef\xbb\xbfhello!' ' hello!'; do
      rm -f "$SENT"
      out=$(LC_ALL=$loc "$here/remote-session" start n n --mode default --cli "$cli" "$text" 2>&1); rc=$?
      [ "$rc" = 0 ] && [ -s "$SENT" ] && ok "$cli start accepts $(printf %q "$text") under $loc" || bad "$cli start control: exit $rc: $out"
    done
  done
  rm -f "$SENT"
  out=$(LC_ALL=$loc "$here/remote-session" start n n --mode default '/compact' 2>&1); rc=$?
  [ "$rc" = 0 ] && [ -s "$SENT" ] && ok "Claude start accepts a slash command under $loc" || bad "Claude slash start: exit $rc: $out"
done

rs_summary
