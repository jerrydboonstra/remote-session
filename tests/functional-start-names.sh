#!/usr/bin/env bash
# functional-start-names.sh: `remote-session start --tmux-name N` names the tmux session N in place of rs-<name>, and N is the name
# send, idle, screen, stop and list take afterwards; `--session-name T` passes claude its own -n T; with neither, nothing changes
# (the session is rs-<name> and claude gets no -n). A name already taken is refused and the owner's own session is left alone.
# A fake claude (a copy of cat, named as claude's binary is) records its arguments and what it is sent, in a throwaway tmux
# server in local mode. Runs offline, on Linux or a Mac. Usage: tests/functional-start-names.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (tmux names the pane's command from the program running); see rs_claude_copy
rs_claude_copy cat "$t/cat/claude"
# the fake claude: records its arguments one per line in args.<dir>, logs the SessionStart event the hooks would, draws a
# prompt, then copies its input to got.<dir>
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
printf '%s\n' "\$@" > "$t/args.\$(basename "\$PWD")"
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/cat/claude" > "$t/got.\$(basename "\$PWD")"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
S=$HOME/.local/state/remote-session
busy() { echo "$(date +%s) PreToolUse" >> "$S/$1.events"; }
stopped() { echo "$(date +%s) Stop" >> "$S/$1.events"; }
up() { tmux has-session -t "=$1" 2>/dev/null; }
got() { local i; for i in $(seq 1 80); do [ "$(cat "$t/got.$1" 2>/dev/null)" = "$2" ] && return 0; sleep 0.25; done; return 1; }   # poll
args() { tr '\n' '|' < "$t/args.$1"; }

echo "== no flag: rs-<name>, and no -n"
rs start plain dflt --mode default --no-remote-control
[ "$rc" = 0 ] && up rs-plain && ! grep -qx -- '-n' "$t/args.dflt" && ok "rs-plain, claude gets no -n ($(args dflt))" || bad "default start: exit $rc: $out; args $(args dflt)"
rs idle plain; [ "$rc" = 0 ] && ok "idle plain reaches it" || bad "idle plain: exit $rc: $out"

echo "== --tmux-name and --session-name"
rs start ignored ren --mode default --no-remote-control --tmux-name sfa-remote --session-name "Sfa Remote"
[ "$rc" = 0 ] && up sfa-remote && ! up rs-sfa-remote && ! up rs-ignored && ok "the tmux session is sfa-remote, with no rs- one beside it" || bad "start: exit $rc: $out"
grep -qx -- '-n' "$t/args.ren" && [ "$(grep -x -A1 -- '-n' "$t/args.ren" | tail -1)" = "Sfa Remote" ] && ok "claude gets -n 'Sfa Remote'" || bad "no -n: $(args ren)"
rs idle sfa-remote; [ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle sfa-remote: idle" || bad "idle: exit $rc: $out"
rs screen sfa-remote; [ "$rc" = 0 ] && grep -q '^❯' <<<"$out" && ok "screen sfa-remote reads its prompt" || bad "screen: exit $rc: $out"
busy sfa-remote
rs send sfa-remote "hello there"
[ "$rc" = 0 ] && ok "send sfa-remote is accepted" || bad "send: exit $rc: $out"
stopped sfa-remote; got ren "hello there" && ok "and claude reads it" || bad "claude read: $(cat "$t/got.ren" 2>/dev/null)"
rs list; grep -q '^sfa-remote ' <<<"$out" && grep -q '^plain ' <<<"$out" && ok "list shows sfa-remote and plain" || bad "list: $out"

echo "== a name that is taken"
rs start again ren2 --mode default --no-remote-control --tmux-name sfa-remote
[ "$rc" = 5 ] && grep -q 'already running' <<<"$out" && up sfa-remote && ok "a running --tmux-name is refused (5), and it keeps running" || bad "taken: exit $rc: $out"
tmux new-session -d -s mine 'sleep 600'
rs start again ren3 --mode default --no-remote-control --tmux-name mine
[ "$rc" = 5 ] && up mine && ok "an owner's own session of that name is refused (5) and left running" || bad "owner's session: exit $rc: $out"
# a stale marker for a name the owner now uses: the marker holds the id of the session it was written for, so it claims nothing
: > "$S/mine.plain"
rs stop mine; [ "$rc" = 0 ] && grep -q "was not running" <<<"$out" && up mine && [ ! -f "$S/mine.plain" ] && ok "stop mine (a stale marker, no events file) leaves the owner's session running and clears the marker" || bad "stop mine: exit $rc: $out"
tmux kill-session -t =mine
# what a crash leaves: the marker AND the events file survive, the tmux server does not, and the owner then starts a session of that name
rs start ignored ren5 --mode default --no-remote-control --tmux-name crash
[ "$rc" = 0 ] && up crash && ok "crash case: started crash" || bad "crash start: exit $rc: $out"
stopped crash
tmux kill-session -t =crash
tmux new-session -d -s crash 'printf "owner draft"; sleep 600'; rs_wait_pane =crash: 'owner draft' 5
[ -f "$S/crash.plain" ] && [ -f "$S/crash.events" ] && ok "crash case: marker and events file are both left behind" || bad "crash case: files: $(ls "$S" | grep '^crash\.' | tr '\n' ' ')"
rs list; ! grep -q '^crash ' <<<"$out" && ok "list does not claim the owner's session of a stale marker's name" || bad "list claims crash: $out"
rs idle crash; ! grep -qx 'idle\|busy' <<<"$out" && ok "idle crash does not read the owner's session (exit $rc: $out)" || bad "idle crash read it: exit $rc: $out"
rs stop crash; ! grep -q '^stopped' <<<"$out" && up crash && [ ! -f "$S/crash.plain" ] && ok "stop crash leaves the owner's session running and clears the stale marker" || bad "stop crash: exit $rc: $out; up: $(up crash && echo yes || echo no)"
tmux kill-session -t =crash; rm -f "$S"/crash.*
rs start rs-twin ren4 --mode default --no-remote-control --tmux-name plain
[ "$rc" = 5 ] && grep -q 'rs-plain is already running' <<<"$out" && ok "a --tmux-name that would share records with a running rs- session is refused (5)" || bad "twin: exit $rc: $out"

rs start sfa-remote ren6 --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q 'already running as a --tmux-name session' <<<"$out" && up sfa-remote && ! up rs-sfa-remote && ok "a start without --tmux-name beside a running --tmux-name session of that name is refused (5)" || bad "other way round: exit $rc: $out"

echo "== bad values"
for v in Bad_Name rs/x UPPER; do
  rs start v1 v1dir --mode default --no-remote-control --tmux-name "$v"
  [ "$rc" = 64 ] && ok "--tmux-name $v: refused here (64)" || bad "--tmux-name $v: exit $rc: $out"
done
rs start v1 v1dir --mode default --no-remote-control --tmux-name rs-foo
[ "$rc" = 64 ] && ok "a --tmux-name starting rs- is refused (64)" || bad "rs- name: exit $rc: $out"
rs start Bad_Name v1dir --mode default --no-remote-control --tmux-name fine-name
[ "$rc" = 5 ] && grep -q 'lowercase slug' <<<"$out" && ! up fine-name && ok "a bad <name> is refused beside a good --tmux-name (5)" || bad "bad name: exit $rc: $out"
rs start v1 v1dir --mode default --no-remote-control --session-name "$(printf 'x%.0s' $(seq 1 81))"
[ "$rc" = 64 ] && ok "an 81-byte --session-name is refused (64)" || bad "81 bytes: exit $rc: $out"
rs start v1 v1dir --mode default --no-remote-control --session-name ""
[ "$rc" = 64 ] && ok "an empty --session-name is refused (64)" || bad "empty: exit $rc: $out"
rs start v1 v1dir --mode default --no-remote-control --session-name "$(printf 'a\nb')"
[ "$rc" = 64 ] && ok "a two-line --session-name is refused (64)" || bad "two-line: exit $rc: $out"

echo "== stop, and the default again"
rs stop sfa-remote; [ "$rc" = 0 ] && grep -q '^stopped sfa-remote' <<<"$out" && ! up sfa-remote && [ ! -f "$S/sfa-remote.plain" ] && ok "stop sfa-remote ends it and clears its marker" || bad "stop: exit $rc: $out"
rs start sfa-remote ren5 --mode default --no-remote-control
[ "$rc" = 0 ] && up rs-sfa-remote && ! up sfa-remote && ok "the same name started without --tmux-name is rs-sfa-remote again" || bad "restart: exit $rc: $out"
rs idle sfa-remote; [ "$rc" = 0 ] && ok "and idle sfa-remote finds the rs- one" || bad "idle after restart: exit $rc: $out"
stopped sfa-remote; rs stop sfa-remote; stopped plain; rs stop plain

rs_summary
