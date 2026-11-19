#!/usr/bin/env bash
# integration-start-restart-on-update.sh: a start whose claude shows "✔ Update installed · Restart to apply" restarts it once, before
# the prompt, so the session runs the installed version: /exit first, the tmux session killed only if claude is still
# running 10 s later, then the same command line again. A notice on the second screen too gets a warning, not a third
# launch. A fake claude (a copy of bash under claude's name, so the process table knows it) in a throwaway tmux server in
# local mode counts its launches, records its arguments and its shell, and ends on /exit unless told to ignore it.
# Runs offline, on Linux or a Mac. Usage: tests/integration-start-restart-on-update.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET REMOTE_SESSION_RUNS; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
ST=$HOME/.local/state/remote-session
mkdir -p "$HOME/runs" "$ST" "$t/bin" "$t/sh"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# bash under claude's name: run by a link named claude, the reader below shows in the process table as claude, as
# claude_alive looks for it
rs_claude_copy bash "$t/sh/claude"
[ "$("$t/sh/claude" -c 'echo x' 2>/dev/null)" = x ] || { echo "bash won't run under the name claude here"; exit 2; }
# the session's input, a line at a time: /exit ends it (logging SessionEnd, as claude's hook does) unless <name>.deaf exists
cat > "$t/reader.sh" <<'EOS'
while IFS= read -r line; do
  if [ "$line" = /exit ] && [ ! -e "$T/$N.deaf" ]; then echo exit >> "$T/$N.exits"; echo "$(date +%s) SessionEnd" >> "$RS_EVENTS"; exit 0; fi
  [ "$line" = /exit ] && { echo ignored >> "$T/$N.exits"; continue; }
  printf '%s %s\n' "$L" "$line" >> "$T/$N.got"
done
EOS
# the fake claude: <name>.notice says when it shows the update notice (first: on its first launch, always: on every one)
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
N=\$(basename "\$PWD"); n=\$(( \$(cat "$t/\$N.launches" 2>/dev/null || echo 0) + 1 )); echo "\$n" > "$t/\$N.launches"
printf '%s\n' "\$*" > "$t/\$N.args.\$n"; echo "\$PPID" > "$t/\$N.shell.\$n"
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
w=\$(cat "$t/\$N.notice" 2>/dev/null)
if [ "\$w" = always ] || { [ "\$w" = first ] && [ "\$n" = 1 ]; }; then printf '  ✔ Update installed · Restart to apply\n'; fi
r=\$(printf '─%.0s' \$(seq 1 40))
printf '%s\n❯ \n%s\n  ⏸ manual mode on\n' "\$r" "\$r"
T=$t N=\$N L=\$n exec "$t/sh/claude" "$t/reader.sh"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# prompt_event <name>: once the prompt's text reaches the fake claude, log the prompt event its hook would
prompt_event() { ( for _ in $(seq 1 300); do grep -q . "$t/$1.got" 2>/dev/null && break; sleep 0.1; done   # poll
  echo "$(date +%s) UserPromptSubmit" >> "$ST/$1.events" ) & }
launches() { cat "$t/$1.launches" 2>/dev/null || echo 0; }
pane_shell() { tmux display -p -t "=${2:-rs-$1}:" '#{pane_pid}' 2>/dev/null; }

echo "== the notice on the first screen only: one restart, then the prompt"
mkdir -p "$HOME/runs/a"; echo first > "$t/a.notice"; prompt_event a
rs start a a --mode default "Reply with the word ONE."
[ "$rc" = 0 ] && ok "start exits 0" || bad "start: exit $rc: $out"
[ "$(launches a)" = 2 ] && ok "claude was launched twice" || bad "launches: $(launches a)"
grep -qx 'restarted a: Claude Code had installed an update' <<<"$out" && ok "it says so in one line" || bad "no restarted line: $out"
[ "$(grep -n 'restarted a' <<<"$out" | cut -d: -f1)" -lt "$(grep -n '^started a' <<<"$out" | cut -d: -f1)" ] 2>/dev/null \
  && ok "the restarted line comes before started" || bad "order: $out"
[ "$(grep -c 'Reply with the word ONE' "$t/a.got" 2>/dev/null)" = 1 ] && grep -q '^2 Reply with the word ONE' "$t/a.got" && ok "the prompt was delivered once, to the restarted claude" || bad "got: $(cat "$t/a.got" 2>/dev/null)"
[ "$(cat "$t/a.exits" 2>/dev/null)" = exit ] && ok "the restart sent /exit, and claude ended on it" || bad "exits: $(cat "$t/a.exits" 2>/dev/null)"
[ -n "$(pane_shell a)" ] && [ "$(pane_shell a)" = "$(cat "$t/a.shell.1")" ] && [ "$(cat "$t/a.shell.1")" = "$(cat "$t/a.shell.2")" ] \
  && ok "the session was not killed: both claudes ran in the same pane's shell" || bad "shells: pane $(pane_shell a), $(cat "$t/a.shell.1") then $(cat "$t/a.shell.2")"
! grep -q 'still shows the update notice' <<<"$out" && ok "no warning once the notice is gone" || bad "warned: $out"

echo "== the notice on both screens: two launches, a warning, exit 0"
mkdir -p "$HOME/runs/b"; echo always > "$t/b.notice"
rs start b b --mode default
[ "$rc" = 0 ] && [ "$(launches b)" = 2 ] && ok "exit 0, exactly two launches" || bad "exit $rc, launches $(launches b): $out"
grep -q 'warning: still shows the update notice after one restart' <<<"$out" && ok "a warning, not a third launch" || bad "no warning: $out"

echo "== no notice: one launch, no restart"
mkdir -p "$HOME/runs/c"
rs start c c --mode default
[ "$rc" = 0 ] && [ "$(launches c)" = 1 ] && ok "exit 0, one launch" || bad "exit $rc, launches $(launches c): $out"
! grep -q restarted <<<"$out" && [ ! -e "$t/c.exits" ] && ok "no restarted line, no /exit" || bad "restarted anyway: $out"

echo "== a claude that ignores /exit is killed after 10 s, and the session made again"
mkdir -p "$HOME/runs/d"; echo first > "$t/d.notice"; touch "$t/d.deaf"; prompt_event d
s0=$(date +%s); rs start d d --mode default "Reply with the word TWO."; s1=$(date +%s)
[ "$rc" = 0 ] && [ "$(launches d)" = 2 ] && ok "exit 0, two launches" || bad "exit $rc, launches $(launches d): $out"
[ "$(cat "$t/d.exits" 2>/dev/null)" = ignored ] && [ $((s1 - s0)) -ge 10 ] && ok "it sent /exit and waited 10 s for it" || bad "exits $(cat "$t/d.exits" 2>/dev/null), took $((s1 - s0)) s"
[ -n "$(pane_shell d)" ] && [ "$(pane_shell d)" != "$(cat "$t/d.shell.1")" ] && [ "$(pane_shell d)" = "$(cat "$t/d.shell.2")" ] \
  && ok "the second claude runs in a new pane" || bad "shells: pane $(pane_shell d), $(cat "$t/d.shell.1") then $(cat "$t/d.shell.2")"
[ "$(grep -c 'Reply with the word TWO' "$t/d.got" 2>/dev/null)" = 1 ] && grep -q '^2 Reply with the word TWO' "$t/d.got" && ok "the prompt was delivered once, to the new claude" || bad "got: $(cat "$t/d.got" 2>/dev/null)"

echo "== --tmux-name, --allow and --resume keep their flags and records across a killed restart"
id=0b5e2c1a-7d4f-4e9a-9c3b-5a6d7e8f9a0b
mkdir -p "$HOME/runs/e"; echo first > "$t/e.notice"; touch "$t/e.deaf"
rs start e e --mode default --tmux-name named-e --allow 'Bash(echo *)' --resume "$id"
[ "$rc" = 0 ] && [ "$(launches e)" = 2 ] && ok "exit 0, two launches" || bad "exit $rc, launches $(launches e): $out"
[ -n "$(cat "$t/e.args.1" 2>/dev/null)" ] && [ "$(cat "$t/e.args.1")" = "$(cat "$t/e.args.2" 2>/dev/null)" ] && ok "the second launch had the first's arguments" || bad "args: $(cat "$t/e.args.1" 2>/dev/null) / $(cat "$t/e.args.2" 2>/dev/null)"
# (what --allow writes into that file is start's own business, not the restart's: rs-allow-empty-list)
grep -q -- "--resume $id" "$t/e.args.2" && grep -q -- "--settings $ST/named-e.settings.json" "$t/e.args.2" && [ -f "$ST/named-e.settings.json" ] \
  && ok "--resume and the --allow settings file on the restart" || bad "args 2: $(cat "$t/e.args.2" 2>/dev/null)"
tmux has-session -t =named-e 2>/dev/null && ! tmux has-session -t =rs-e 2>/dev/null && ok "the remade session keeps its --tmux-name" || bad "sessions: $(tmux ls 2>&1)"
rs idle named-e
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "its records follow it: idle reads the remade session" || bad "idle named-e: exit $rc: $out"
[ "$(cut -d' ' -f1 "$ST/named-e.plain" 2>/dev/null)" = "$(tmux display -p -t =named-e: '#{session_id}' 2>/dev/null)" ] \
  && ok "the --tmux-name marker names the remade session" || bad "marker: $(cat "$ST/named-e.plain" 2>/dev/null)"

for n in a b c d; do "$here/remote-session" stop "$n" >/dev/null 2>&1; done; "$here/remote-session" stop named-e >/dev/null 2>&1
rs_summary
