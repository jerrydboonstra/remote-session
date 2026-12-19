#!/usr/bin/env bash
# integration-start-secret.sh: `start --secret <scope>` runs claude under the host's `tackroom run`, so the scope's value reaches the
# session's environment and nothing remote-session writes or runs holds it; claude keeps a terminal although tackroom pipes the
# command's output; a bad name, a scope `tackroom status` doesn't list, a host with no tackroom and cloud are refused with nothing
# made; without the flag the launch line is unchanged. A stub tackroom and a fake claude run in a throwaway tmux server
# (TMUX_TMPDIR, its own HOME) behind a tmux that logs its arguments; a fake ssh runs the host script here. Runs offline.
# Usage: tests/integration-start-secret.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
here=$root/bin
real_tmux=$(command -v tmux)
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL XDG_CONFIG_HOME
# the host's PATH without any real tackroom, so "no tackroom" is what it says
clean=""; IFS=:; for p in $PATH; do [ -x "$p/tackroom" ] || clean+="${clean:+:}$p"; done; unset IFS
export HOME=$t/home PATH=$t/bin:$clean REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin" "$t/plug"
echo "export PATH=$t/bin:$clean" > "$HOME/.bash_profile"
rs_trust_stub
S=$HOME/.local/state/remote-session
echo "9.9.9 (fake)" > "$S/live-passed-version"
rs_fake_ssh
canary=canary-$$-$RANDOM$RANDOM
printf '%s' "$canary" > "$t/value"
printf '%s\n' '#!/usr/bin/env bash' "printf '%s\n' \"\$*\" >> '$t/tmux.log'" "exec '$real_tmux' \"\$@\"" > "$t/bin/tmux"; chmod +x "$t/bin/tmux"
# status prints what tackroom 0.1.1 itself printed (tests/fixtures-tackroom/, from a throwaway HOME's config: two ok scopes, a
# deprecated one, a moved one that fails and one set up wrong), so a parser that stops reading that format fails here; run puts the value in the
# variable and pipes the command's stdout and stderr, so a command that wants a terminal has to take it back
cat > "$t/tackroom.stub" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  status) cat "$root/tests/fixtures-tackroom/status.out"; cat "$root/tests/fixtures-tackroom/status.err" >&2; exit 1 ;;
  run) echo "\$2" >> "$t/runs"; shift 3
       [ ! -e "$t/unread" ] || { echo 'tackroom: store command scope gh-push: the command failed' >&2; exit 1; }
       export PROBE_VALUE="\$(cat "$t/value")"
       "\$@" 2>&1 | cat; exit "\${PIPESTATUS[0]}" ;;
esac
EOS
stub_on() { cp "$t/tackroom.stub" "$t/bin/tackroom"; chmod +x "$t/bin/tackroom"; }
stub_on
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  --cloud|*--cloud*) echo cloud >> "$t/clouds" ;;
  *) if [ -e "$t/refuse" ]; then case " \$* " in *" --plugin-dir "*) echo "error: unknown option '--plugin-dir'"; exit 1 ;; esac; fi
     printf '%s' "\${PROBE_VALUE:-}" > "$t/got"; echo \$\$ > "$t/pid"
     seen=piped; [ -t 0 ] && [ -t 1 ] && [ -t 2 ] && seen=terminal   # read before any redirect, which would be what -t 1 saw
     echo "\$seen" > "$t/tty"
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# typed: the launch lines remote-session typed, from the tmux log
typed() { sed -n 's/^.*send-keys -t =rs-[a-z0-9-]*: -l //p' "$t/tmux.log" | grep -F 'RS_EVENTS='; }
nothing_made() { ! "$real_tmux" has-session -t "=rs-$1" 2>/dev/null && [ -z "$(ls "$S/$1".* 2>/dev/null)" ] && [ ! -e "$S/reply-hooks.json" ]; }
wrap="sh -c 'exec \"\$0\" \"\$@\" >/dev/tty 2>&1' env "

echo "== a name tackroom wouldn't take is refused here, before ssh"
mkdir -p "$t/sshlog"; printf '%s\n' '#!/usr/bin/env bash' "echo called >> '$t/ssh.calls'" > "$t/sshlog/ssh"; chmod +x "$t/sshlog/ssh"
for n in 'a$(id)' 'a;b' 'a b' "a'b" 'a"b' 'a,b' 'a_b' 'a.b' 'Ab' '1a' '-a' 'x-login' ''; do
  out=$(PATH=$t/sshlog:$PATH "$here/remote-session" start bad run --mode default --secret "$n" 2>&1); rc=$?
  [ "$rc" = 64 ] && grep -qF -- "--secret takes a tackroom scope name" <<<"$out" && [ ! -e "$t/ssh.calls" ] && ok "'$n': 64, before any ssh" || bad "'$n': exit $rc: $out"
done

echo "== refused before anything is made"
rs start bad run --mode default --secret nosuch
[ "$rc" = 5 ] && [ "$(grep -vc "^remote-session: start-left: " <<<"$out")" = 1 ] && [ "$(tail -n 1 <<<"$out")" = "remote-session: start-left: none" ] && grep -qF -- "--secret nosuch: tackroom on fake-host has no usable scope of that name; nothing was started" <<<"$out" && nothing_made bad \
  && ok "a scope status doesn't list: one line naming the host and scope" || bad "nosuch: exit $rc: $out"
rs start bad run --mode default --secret bad-one
[ "$rc" = 5 ] && [ "$(grep -vc "^remote-session: start-left: " <<<"$out")" = 1 ] && [ "$(tail -n 1 <<<"$out")" = "remote-session: start-left: none" ] && grep -qF "fake-host has no usable scope of that name (tackroom: store command scope bad-one: no ref is set)" <<<"$out" && nothing_made bad \
  && ok "a scope set up wrong: tackroom's own line with it" || bad "bad-one: exit $rc: $out"
rs start bad run --mode default --secret gh-push --secret broke
[ "$rc" = 5 ] && grep -qF -- "--secret broke: " <<<"$out" && grep -qF "(broke proton-pass moved-failed)" <<<"$out" && nothing_made bad && ok "a moved scope that fails: refused" || bad "broke: exit $rc: $out"
rm -f "$t/bin/tackroom"
rs start bad run --mode default --secret gh-push
[ "$rc" = 5 ] && [ "$(grep -vc "^remote-session: start-left: " <<<"$out")" = 1 ] && [ "$(tail -n 1 <<<"$out")" = "remote-session: start-left: none" ] && grep -qF -- "--secret gh-push: no tackroom on fake-host's login shell PATH; nothing was started" <<<"$out" && nothing_made bad \
  && ok "no tackroom: one line naming the host and scope" || bad "no tackroom: exit $rc: $out"
rs start none run --mode default
[ "$rc" = 0 ] && ok "no tackroom and no --secret: starts" || bad "none: exit $rc: $out"
rs stop none
stub_on

echo "== the value reaches the session and nothing remote-session writes or runs"
for h in fake-host local; do
  rm -f "$t/got" "$t/tty" "$t/tmux.log" "$t/runs"
  REMOTE_SESSION_HOST=$h rs start sec run --mode default --secret gh-push
  [ "$rc" = 0 ] && [ "$(cat "$t/got" 2>/dev/null)" = "$canary" ] && ok "$h: claude has the value" || bad "$h: exit $rc: $out"
  [ "$(cat "$t/tty" 2>/dev/null)" = terminal ] && ok "$h: claude's stdin, stdout and stderr are the terminal" || bad "$h: claude got a pipe"
  line=$(typed)
  [[ $line == "tackroom run gh-push -- ${wrap}RS_EVENTS="* ]] && ok "$h: typed under tackroom run, RS_EVENTS= first after env" || bad "$h typed: $line"
  procs=$(ps -A -ww -o args=)
  grep -qF "$canary" <<<"$procs$out" && bad "$h: the value is in a process's arguments or the output" || ok "$h: not in any process's arguments or start's output"
  seen=$("$real_tmux" capture-pane -p -J -S - -t =rs-sec:)
  { grep -qF "$canary" "$t/tmux.log" || grep -qF "$canary" <<<"$seen"; } && bad "$h: the value is in a tmux command or the pane" || ok "$h: not in a tmux command or on the screen"
  rs idle sec; o=$out; rs screen sec --lines 50; o+=$out; rs list; o+=$out; REMOTE_SESSION_HOST=$h rs stop sec; o+=$out
  { grep -qF "$canary" <<<"$o" || grep -rqF "$canary" "$HOME"; } && bad "$h: the value is in idle, screen, list, stop or a file under HOME" || ok "$h: not in later output or any file under HOME"
  ! kill -0 "$(cat "$t/pid")" 2>/dev/null && ok "$h: stop ends claude under the wrapper" || bad "$h: claude outlived stop"
done

echo "== two scopes, one given twice"
rm -f "$t/runs" "$t/tmux.log"
rs start two run --mode default --secret gh-push --secret old-one --secret gh-push
[ "$rc" = 0 ] && [ "$(cat "$t/runs" 2>/dev/null)" = gh-push,old-one ] && ok "one tackroom run with both, a deprecated one accepted" || bad "two: exit $rc: $out; run got: $(cat "$t/runs" 2>/dev/null)"
rs stop two

echo "== a value tackroom can't read at launch: its line, at once, and nothing left running"
: > "$t/unread"; began=$(date +%s); rs start unread run --mode default --secret gh-push; took=$(( $(date +%s) - began ))
[ "$rc" = 5 ] && grep -qF "claude didn't start: tackroom: store command scope gh-push: the command failed; stopped it" <<<"$out" && [ "$took" -lt 30 ] \
  && ! "$real_tmux" has-session -t =rs-unread 2>/dev/null && ok "refused in ${took}s with tackroom's line" || bad "unread: exit $rc after ${took}s: $out"
rm -f "$t/unread"

echo "== without the flag the launch line is unchanged"
rm -f "$t/tmux.log"; rs start same run --mode default; plain=$(typed); rs stop same
rm -f "$t/tmux.log"; rs start same run --mode default --secret second; with=$(typed); rs stop same
# the line as the version before --secret typed it
today="RS_EVENTS=$S/same.events RS_STATUS=$S/same.status DISABLE_AUTOUPDATER=1 CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false claude --permission-mode default --settings $S/reply-hooks.json --plugin-dir $S/mod"
[ "$plain" = "$today" ] && ok "without --secret: the same line as before" || bad "plain line: $plain; before: $today"
[ -n "$plain" ] && [ "$with" = "tackroom run second -- $wrap$plain" ] && ok "the flag only puts the wrapper in front" || bad "plain: $plain / with: $with"

echo "== the restart without --plugin-dir keeps the wrapper"
echo 1 > "$t/refuse"; rm -f "$t/tmux.log" "$t/got"
rs start ref run --mode default --secret gh-push --plugin-dir "$t/plug"
[ "$rc" = 0 ] && [ "$(typed | grep -c "^tackroom run gh-push -- ")" = 2 ] && [ "$(typed | grep -c .)" = 2 ] && [ "$(cat "$t/got" 2>/dev/null)" = "$canary" ] \
  && ok "both launch lines are wrapped" || bad "ref: exit $rc: $out; typed: $(typed)"
rs stop ref; rm -f "$t/refuse"

echo "== reload --all reaches a --secret session, whose pane tmux names after tackroom's shell"
# claude has to be a process of that name here (the reload fallback reads the process table) and answer /reload-plugins
rs_claude_copy bashcopy "$t/real/claude"
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/reload-claude.sh"
cat > "$t/reload-claude.sh" <<'EOS'
[ "${1:-}" = --version ] && { echo "9.9.9 (fake)"; exit 0; }
echo "$(date +%s) SessionStart" >> "$RS_EVENTS"
bar=────────────────────────────────────────
buf="" n=0
draw() { clear; printf '  ✻ Worked for 2s · done %s\n\n%s\n❯ %s\n%s\n  ⏸ manual mode on\n' "$(date '+%I:%M %p')" "$bar" "$buf" "$bar"
  for ((i = 0; i < n; i++)); do echo "  Reloaded: 1 plugin"; done; }
draw
while IFS= read -rsn1 ch; do
  if [ -z "$ch" ]; then [ "$buf" != /reload-plugins ] || n=$((n + 1)); buf=""; else buf+=$ch; fi
  draw
done
EOS
rs start rel run --mode default --secret gh-push
[ "$rc" = 0 ] && ok "started" || bad "rel: exit $rc: $out"
name=$("$real_tmux" display -p -t =rs-rel: '#{pane_current_command}')
[ "$name" != claude ] && ok "tmux names the pane $name, not claude" || bad "the pane reads claude: the case isn't covered"
rs reload --all
[ "$rc" = 0 ] && grep -qx 'rel: reloaded' <<<"$out" && ok "reload --all: rel: reloaded" || bad "reload --all: exit $rc: $out"
# a second pane of that session, a claude only in its background: each pane is judged by what holds its own terminal
"$real_tmux" split-window -d -t =rs-rel: "exec bash -c 'set -m; $t/real/claude -c \"sleep 600; :\" & exec sleep 600'"
for i in $(seq 1 50); do "$real_tmux" list-panes -t =rs-rel: -F '#{pane_current_command}' | grep -qx sleep && break; sleep 0.1; done   # poll: the new pane to be sleep, not its shell
rs reload --all
grep -qx 'rel: reloaded' <<<"$out" && grep -qx 'rel: not Claude Code (sleep)' <<<"$out" && ok "a pane with claude only in its background is left alone" || bad "split: exit $rc: $out"
rs stop rel

echo "== cloud takes no --secret"
rs cloud c run --model opus --secret gh-push "a prompt"
[ "$rc" = 64 ] && [ "$(grep -c . <<<"$out")" = 1 ] && grep -qF -- "--secret does not apply to a cloud session" <<<"$out" && [ ! -e "$t/clouds" ] && ok "cloud: 64, one line, no claude --cloud" || bad "cloud: exit $rc: $out"

echo "== capabilities, the skill and the README name it"
rs capabilities
grep -qx secret <<<"$out" && ok "capabilities lists secret" || bad "capabilities: $out"
bullet=$(grep -F -- '`--secret SCOPE`' "$root/skills/remote-session/sections/start-options.md")
grep -q 'tackroom' <<<"$bullet" && grep -q 'nothing is masked' <<<"$bullet" && ok "the skill's bullet: tackroom, and that nothing is masked" || bad "bullet: $bullet"
line=$(grep -F -- '--secret' "$root/README.md")
grep -q 'tackroom' <<<"$line" && grep -q 'nothing is masked' <<<"$line" && ok "the README says the same" || bad "README: $line"
rs_summary
