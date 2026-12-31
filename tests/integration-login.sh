#!/usr/bin/env bash
# integration-login.sh: `login` starts a provider's own sign-in in tmux session rs-login-<name> and prints its address (Claude) or its
# address and code (Codex --device-auth), taken from screens captured on a Linux test host (tests/fixtures-login); --paste types one stdin
# line into the pane and leaves it in no argument, no file, no tmux buffer and no scrollback; --check reads the provider's status
# (stub commands), closes the pane and exits 0 signed in or 1 not. Stub claude and codex, a throwaway tmux server, local mode;
# offline, Linux or a Mac. Usage: tests/integration-login.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs the stubs in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd); fx=$here/tests/fixtures-login
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; real_tmux=$(command -v tmux); export REAL_TMUX=$real_tmux; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local RS_LOGIN_WAIT=8 T=$t FX=$fx
# Only this run's home and temp folder can hold files written by login. The stub's $t/got stays outside both.
export TMPDIR="$t/tmp"
mkdir -p "$TMPDIR" || exit 2
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
# a tmux that logs every argument list it is given before it runs the real one: the line must be in none of them
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$T/tmux-argv"\nexec "$REAL_TMUX" "$@"\n' > "$t/bin/tmux"; chmod +x "$t/bin/tmux"
CODE='ZZtop-secret-91'
# claude: `auth login` draws its fixture, reads the pasted line, which the terminal echoes onto its screen as a real one may, and keeps it where the test looks;
# `auth status` answers from $T/claude-in. nologin: draws nothing at all
rs_fake_claude "$t/bin/claude" <<'EOS'
#!/usr/bin/env bash
case "$*" in
  'auth login') [ ! -e "$T/nologin" ] || exec sleep 60
    cat "$FX/claude-auth-login.screen"; IFS= read -r l; printf '%s\n' "$l" > "$T/got"
    # redraw: a provider still working draws its frame again, with what was typed, after the paste; then it ends
    if [ -e "$T/redraw" ]; then sleep 3; printf 'frame: %s\n' "$l"; exit 0; fi   # hold: the redraw comes a moment after the Enter
    exec sleep 60 ;;
  'auth status') if [ -e "$T/claude-in" ]; then echo '{"loggedIn": true, "authMethod": "claude.ai", "email": "private-account@example.invalid"}'
    else echo '{"loggedIn": false}'; fi ;;
esac
EOS
rs_fake_claude "$t/bin/codex" <<'EOS'
#!/usr/bin/env bash
case "$*" in
  'login --device-auth') cat "$FX/codex-device-auth.screen"; exec sleep 60 ;;
  'login status') [ -e "$T/codex-in" ] && { echo "Logged in as private-account@example.invalid"; exit 0; }; echo "Not logged in"; exit 1 ;;
esac
EOS
rs() { out=$("$here/bin/remote-session" "$@" 2>&1); rc=$?; }
up() { tmux -u has-session -t "=rs-login-$1" 2>/dev/null; }

echo "== claude: the address, from the captured screen"
rs login c1 claude
[ "$rc" = 0 ] && grep -qx 'address: https://PLACEHOLDER.invalid/ADDRESS' <<<"$out" && ! grep -q '^code:' <<<"$out" && ok "prints the address and no code, exit 0" || bad "claude login: exit $rc: $out"
up c1 && ok "the pane is left waiting" || bad "no pane rs-login-c1"
rs login c1 claude
[ "$rc" = 5 ] && grep -q 'already running' <<<"$out" && ok "a second login for the name is refused" || bad "second login: exit $rc: $out"

echo "== codex: the address and the code"
rs login x1 codex
[ "$rc" = 0 ] && grep -qx 'address: https://PLACEHOLDER.invalid/ADDRESS' <<<"$out" && grep -qx 'code: XXXX-XXXXX' <<<"$out" && ok "prints the address and the code, exit 0" || bad "codex login: exit $rc: $out"
rs login x1 --paste <<<"$CODE"
[ "$rc" = 5 ] && grep -q 'takes no pasted line' <<<"$out" && ok "codex --paste is refused" || bad "codex paste: exit $rc: $out"
[ "$(tmux -u capture-pane -p -S - -t =rs-login-x1: | grep -c "$CODE")" = 0 ] && ok "the refused line reached no pane" || bad "the codex pane holds the line"

echo "== no address in time"
touch "$t/nologin"; RS_LOGIN_WAIT=2 rs login n1 claude; rm -f "$t/nologin"
[ ! -e "$HOME/.local/state/remote-session/rs-login-n1.provider" ] && ok "and no provider record is left" || bad "a provider record is left for n1"
[ "$rc" = 5 ] && grep -q 'no sign-in address' <<<"$out" && ! up n1 && ok "exit 5 and the pane is gone" || bad "no address: exit $rc, up=$(up n1 && echo yes || echo no): $out"
rs login Bad_Name claude
[ "$rc" = 5 ] && ok "a name that is not a slug is refused" || bad "bad name: exit $rc: $out"

echo "== --paste: the line reaches the stub and nothing else"
( while :; do ps -ww -eo args= | grep -F "$CODE" | grep -vF 'grep -F' >> "$t/ps-hits"; sleep 0.05; done ) & sampler=$!   # hold: a sampler's interval, nothing to poll for
RS_LOGIN_PASTE_WAIT=1 rs login c1 --paste < <(printf '%s\n' "$CODE")
rs_wait_file "$t/got" 10 >/dev/null
sleep 0.5   # hold: one last sampler round after the paste
kill "$sampler" 2>/dev/null; wait "$sampler" 2>/dev/null
[ "$rc" = 0 ] && grep -q "still running after 1s" <<<"$out" && ok "paste exits 0 and says a sign-in still running was cleared anyway" || bad "paste: exit $rc: $out"
[ "$(cat "$t/got" 2>/dev/null)" = "$CODE" ] && ok "the stub received the line on its input" || bad "the stub got: $(cat "$t/got" 2>/dev/null)"
[ ! -s "$t/ps-hits" ] && ok "the line was in no process's arguments" || bad "the line showed in ps: $(head -2 "$t/ps-hits")"
! grep -rqF "$CODE" "$HOME/.local" 2>/dev/null && ok "no file under the state folder holds it" || bad "a state file holds the line: $(grep -rlF "$CODE" "$HOME/.local")"
up c1 && [ "$(tmux -u capture-pane -p -S - -t =rs-login-c1: | grep -c "$CODE")" = 0 ] && ok "the pane's screen and history hold no copy" || bad "the pane holds the line"
! grep -qF "$CODE" "$t/tmux-argv" && ok "no tmux command was given the line as an argument" || bad "tmux was given the line: $(grep -F "$CODE" "$t/tmux-argv" | head -1 | cut -c1-80)"
grep -rlF "$CODE" "$t/home" "$t/tmp" >/dev/null
case $? in
  0) bad "a file holds the line" ;;
  1) ok "no file under the home or temp folder holds it" ;;
  *) bad "could not search the home and temp folders" ;;
esac
[ "$(tmux -u list-buffers 2>/dev/null | wc -l | tr -d ' ')" = 0 ] && ok "no tmux buffer is left" || bad "tmux buffers: $(tmux -u list-buffers)"
rs login nope --paste <<<"$CODE"
[ "$rc" = 5 ] && grep -q 'is not running' <<<"$out" && ok "paste to no pane is refused" || bad "paste, no pane: exit $rc: $out"
rs login c1 --paste </dev/null
[ "$rc" != 0 ] && ok "an empty stdin pastes nothing (exit $rc)" || bad "empty paste exit 0"
rs login c1 --paste < <(printf 'bad\033[31mline\n')
[ "$rc" != 0 ] && ok "a line with an escape byte is refused" || bad "an escape byte was pasted"
! tmux -u capture-pane -p -S - -t =rs-login-c1: | grep -q 'badline\|bad.*line' && ok "and nothing of it reached the pane" || bad "the refused line reached the pane"

echo "== a provider that redraws its prompt after the paste (the reset waits for the sign-in to end)"
touch "$t/redraw"; rs login rd claude; rm -f "$t/got"
rs login rd --paste <<<"$CODE"
[ "$rc" = 0 ] && grep -q 'its sign-in has ended' <<<"$out" && ok "paste exits 0 once the sign-in has ended" || bad "redraw paste: exit $rc: $out"
# the stub redraws about 3s after the Enter: wait for that frame (or the end of the stub), then the pane must hold no copy
for _ in $(seq 40); do tmux -u capture-pane -p -S - -t =rs-login-rd: 2>/dev/null | grep -q '^frame:' && break; sleep 0.25; done   # hold: a bound on the stub's redraw
up rd && [ "$(tmux -u capture-pane -p -S - -t =rs-login-rd: | grep -c "$CODE")" = 0 ] && ok "the late redraw's copy of the line is gone too" || bad "the redrawn line is still in the pane"
rm -f "$t/redraw"; rs login rd --check >/dev/null

echo "== --check"
rs login c1 --check
[ "$rc" = 1 ] && grep -qx 'claude: not signed in' <<<"$out" && ! up c1 && ok "signed out: exit 1, the pane closed" || bad "check out: exit $rc, up=$(up c1 && echo yes || echo no): $out"
rs login c1 claude; touch "$t/claude-in"; rs login c1 --check
[ "$rc" = 0 ] && grep -qx 'claude: signed in (claude.ai)' <<<"$out" && ! grep -q 'private-account' <<<"$out" && ! up c1 && ok "signed in: exit 0, the pane closed, no account named" || bad "check in: exit $rc: $out"
rs login x1 --check
[ "$rc" = 1 ] && ! up x1 && ok "codex signed out: exit 1, the pane closed" || bad "codex check out: exit $rc: $out"
rs login x1 codex; touch "$t/codex-in"; rs login x1 --check
[ "$rc" = 0 ] && ! grep -q 'private-account' <<<"$out" && ok "codex signed in: exit 0, no account named" || bad "codex check in: exit $rc: $out"
rs login zz --check
[ "$rc" = 5 ] && ok "--check with no login pending is refused" || bad "check, none pending: exit $rc: $out"
rs login c1
[ "$rc" = 64 ] && ok "login with no provider is usage (64)" || bad "usage: exit $rc"
rs_summary
