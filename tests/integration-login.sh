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
  'auth status') if [ -e "$T/slow" ]; then : > "$T/checking"; for _ in $(seq 300); do [ -e "$T/slow" ] || break; sleep 0.1; done; fi   # poll
    if [ -e "$T/claude-in" ]; then echo '{"loggedIn": true, "authMethod": "claude.ai", "email": "private-account@example.invalid"}'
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
echo "== a record left from an earlier sign-in, and an ordinary session under its name"
rm -f "$t/claude-in"
# a keeper session holds the throwaway server up, so it numbers sessions on as a long-lived server does; a server started again
# within the same second would give the new session the old id and start time
tmux new-session -d -s keeper 'exec cat'
# stale <name>: a sign-in leaves its record behind, then an ordinary session takes the tmux name
stale() { rs login "$1" claude; tmux kill-session -t "=rs-login-$1"; tmux new-session -d -s "rs-login-$1" -x 200 -y 50 'echo keep-this; exec cat'
  for _ in $(seq 40); do scr "$1" | grep -q keep-this && break; sleep 0.1; done; }   # poll
scr() { tmux -u capture-pane -p -S - -t "=rs-login-$1:" 2>/dev/null; }
rec() { printf '%s' "$HOME/.local/state/remote-session/rs-login-$1.provider"; }
stale s1
RS_LOGIN_PASTE_WAIT=1 rs login s1 --paste <<<"$CODE"
if [ "$rc" = 5 ]; then
  ok "--paste is refused"
else bad "stale paste: exit $rc: $out"; fi
if [ "$(scr s1 | grep -c "$CODE")" = 0 ] && scr s1 | grep -q keep-this; then
  ok "that session got no text and keeps its screen"
else bad "stale paste touched the session: $(scr s1 | head -5)"; fi
rs login s1 --check
if up s1; then
  ok "--check leaves that session running"
else bad "stale check ended the session: exit $rc: $out"; fi
if [ "$rc" = 1 ] && grep -q 'left running' <<<"$out"; then
  ok "and says so, with the status's exit code"
else bad "stale check: exit $rc: $out"; fi
rs login s1 claude
if [ "$rc" = 5 ] && ! grep -q -- '--check' <<<"$out"; then
  ok "start refuses the taken name without pointing at --check"
else bad "start over another session: exit $rc: $out"; fi
echo "== every recorded value must match"
rs login m0 claude
if [[ $(sed -n 2p "$(rec m0)") =~ ^[0-9]+/\$[0-9]+/[0-9]+$ ]]; then
  ok "line 2 is the server's pid, the session's id and its start time"
else bad "record line 2: $(sed -n 2p "$(rec m0)")"; fi
for part in 1 2 3; do
  rs login "m$part" claude
  awk -F/ -v OFS=/ -v p="$part" 'NR==2 { if (p == 1) $1 = "1"; else if (p == 2) $2 = "$999999"; else $3 = "1" } { print }' "$(rec "m$part")" > "$t/rec" && cp "$t/rec" "$(rec "m$part")"
  RS_LOGIN_PASTE_WAIT=1 rs login "m$part" --paste <<<"$CODE"
  if [ "$rc" = 5 ] && [ "$(scr "m$part" | grep -c "$CODE")" = 0 ]; then
    ok "value $part differs: --paste types nothing"
  else bad "value $part differs: exit $rc: $out"; fi
  rs login "m$part" --check
  if up "m$part"; then
    ok "value $part differs: --check leaves the session running"
  else bad "value $part differs: --check ended it: exit $rc: $out"; fi
done
echo "== a second line of another form, and a session with no record"
rs login m4 claude; printf "claude\n\$1 1\n" > "$(rec m4)"
rs login m4 --check
if [ "$rc" = 1 ] && up m4 && grep -q 'left running' <<<"$out"; then
  ok "--check runs to its end and leaves the session running"
else bad "other form: exit $rc: $out"; fi
tmux new-session -d -s rs-login-q1 'exec cat'
rs login q1 claude
if [ "$rc" = 5 ] && grep -q "isn't a sign-in" <<<"$out" && ! grep -q 'older version' <<<"$out"; then
  ok "a session with no record is not called an older version's sign-in"
else bad "no record: exit $rc: $out"; fi
echo "== a sign-in started while a slow --check was still running keeps its record"
# slow_check <name>: a --check in the background, held inside the provider's status command until release
slow_check() { rm -f "$t/checking"; : > "$t/slow"
  "$here/bin/remote-session" login "$1" --check > "$t/slow-check" 2>&1 & checker=$!
  rs_wait_file "$t/checking" 10 >/dev/null; }
release() { kill -0 "$checker" 2>/dev/null || bad "the --check was not held until the release"
  rm -f "$t/slow"; wait "$checker"; crc=$?; }
rs login c2 claude; tmux kill-session -t "=rs-login-c2"
slow_check c2
rs login c2 claude; release
if [ -e "$(rec c2)" ]; then
  ok "the new sign-in's record is there"
else bad "the check deleted the new record: $(cat "$t/slow-check")"; fi
rm -f "$t/got"; RS_LOGIN_PASTE_WAIT=1 rs login c2 --paste <<<"$CODE"
if [ "$rc" = 0 ] && [ "$(cat "$t/got" 2>/dev/null)" = "$CODE" ]; then
  ok "--paste acts on it"
else bad "paste after the slow check: exit $rc: $out"; fi
rs login c2 --check
if up c2; then
  bad "check after the slow check left it up: exit $rc: $out"
else ok "--check closes it"; fi

echo "== the sign-in ends during a slow --check and another session takes its name"
rs login r1 claude
slow_check r1
tmux kill-session -t "=rs-login-r1"; tmux new-session -d -s rs-login-r1 -x 200 -y 50 'exec cat'
release
if up r1; then
  ok "an ordinary session under the name is left running"
else bad "the check ended an ordinary session: $(cat "$t/slow-check")"; fi
if grep -q 'left running' "$t/slow-check"; then
  ok "and the check says so"
else bad "the check did not say it: $(cat "$t/slow-check")"; fi
if [ "$crc" = 1 ]; then
  ok "with the status's exit code"
else bad "ordinary session: exit $crc: $(cat "$t/slow-check")"; fi
if [ -e "$(rec r1)" ]; then
  bad "the old record is still there: $(cat "$(rec r1)")"
else ok "and the old record is gone"; fi
rs login r2 claude
slow_check r2
tmux kill-session -t "=rs-login-r2"; rs login r2 claude
new=$(cat "$(rec r2)" 2>/dev/null)
release
if [ "$crc" = 1 ]; then
  ok "the check keeps the status's exit code"
else bad "new sign-in: exit $crc: $(cat "$t/slow-check")"; fi
if up r2; then
  ok "a new sign-in's session is left running"
else bad "the check ended the new sign-in: $(cat "$t/slow-check")"; fi
if [ -n "$new" ] && [ "$(cat "$(rec r2)" 2>/dev/null)" = "$new" ]; then
  ok "and its record is the one it wrote"
else bad "the check deleted the new sign-in's record: $(cat "$t/slow-check")"; fi

echo "== a one-line record, as versions before 0.9.0 wrote it, beside a running session"
# one_line <name> <action>: what a command says and leaves alone when it can't tell whose session holds the name
one_line() {
  RS_LOGIN_PASTE_WAIT=1 rs login "$1" "$2" <<<"$CODE"
  if [ "$rc" = 5 ] && grep -q 'older version' <<<"$out" && up "$1" && [ "$(scr "$1" | grep -c "$CODE")" = 0 ] && [ "$(cat "$(rec "$1")" 2>/dev/null)" = claude ]; then
    ok "$2: says an older version wrote it; nothing typed, killed or removed"
  else bad "one-line $2: exit $rc: $out"; fi
}
# the warning, then the command, then the other way out
warned() {
  if [[ $out == *"before 0.9.0"*"someone's ordinary work"*"Look at it first"*"old sign-in"*"on the host"*"tmux "*"use another name"* ]]; then
    ok "the command comes after the warning, and another name is offered"
  else bad "warning: $out"; fi
}
rs login o1 claude; printf 'claude\n' > "$(rec o1)"
for act in --paste --check claude; do one_line o1 "$act"; warned; done
close=$(grep -oE "tmux (-L [A-Za-z0-9_.-]+ )?kill-session -t '=rs-login-o1'" <<<"$out" | head -1)
if [ -n "$close" ] && eval "$close" && ! up o1; then
  ok "the command it names closes the session"
else bad "close command '$close': $out"; fi
rs login o3 codex; printf 'codex\n' > "$(rec o3)"
rs login o3 --check
if [ "$rc" = 5 ] && grep -q 'older version' <<<"$out" && up o3; then
  ok "a one-line codex record is refused the same way"
else bad "one-line codex: exit $rc: $out"; fi
rs login o1 --check
if [ "$rc" = 1 ] && [ ! -e "$(rec o1)" ]; then
  ok "with no session, a one-line record is handled as before"
else bad "one-line, no session: exit $rc: $out"; fi
echo "== the same on a named tmux socket"
export REMOTE_SESSION_TMUX_SOCKET=lsock
rs login o2 claude; printf 'claude\n' > "$(rec o2)"
RS_LOGIN_PASTE_WAIT=1 rs login o2 --check
close=$(grep -oE "tmux -L lsock kill-session -t '=rs-login-o2'" <<<"$out" | head -1)
if [ "$rc" = 5 ] && [ -n "$close" ] && eval "$close" && ! tmux -u -L lsock has-session -t =rs-login-o2 2>/dev/null; then
  ok "the command carries -L and closes that session"
else bad "named socket: exit $rc, close '$close': $out"; fi
rs_tmux_end lsock
unset REMOTE_SESSION_TMUX_SOCKET
rs_summary
