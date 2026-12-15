#!/usr/bin/env bash
# integration-start-left.sh: start's outcome contract. Every non-zero exit of start but 64 ends stderr with one last line,
# `remote-session: start-left: none` (no session this start made is running: it made none, or stopped the one it made),
# `... running` (it made one and couldn't stop it) or `... unknown` (the ssh connection failed, so it can't tell). Every failure
# after start made the session stops that session first. With a prompt, exit 0 means the brief went in: a UserPromptSubmit or
# turn evidence after the paste, not an empty box alone; a slash-command brief, which fires no UserPromptSubmit, is exempt.
# The fake claude is a copy of bash named claude (rs_claude_copy), whose behaviour $t/how sets; a fake ssh runs the host-side
# script here, in a throwaway tmux server (TMUX_TMPDIR, its own HOME); a tmux wrapper on PATH makes kill-session fail on demand.
# Runs offline. Usage: tests/integration-start-left.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
realtmux=$(command -v tmux)
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_START_WAIT; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin" "$t/real"
# the session's login shell (bash -l) must still find the fake claude
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_fake_ssh
chmod +x "$t/bin/ssh"
# tmux, through a wrapper: with $t/nokill present, kill-session fails and leaves the session up
cat > "$t/bin/tmux" <<EOS
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = kill-session ] && [ -e "$t/nokill" ] && { echo "tmux: kill-session refused (test)" >&2; exit 1; }; done
# with $t/nonew present, new-session makes the session (as another start would have) but reports failure
for a in "\$@"; do [ "\$a" = new-session ] && [ -e "$t/nonew" ] && { "$realtmux" "\$@"; exit 1; }; done
# with $t/noenter present, a send-keys whose last key is Enter fails, sending nothing, except the first one (the launch
# line's Enter, so claude starts and the start reaches its paste). tm puts -u and -L <socket> first, so send-keys is
# looked for among the arguments, not only as the first
case " \$* " in *" send-keys "*) if [ "\${*: -1}" = Enter ] && [ -e "$t/noenter" ]; then
  [ -e "$t/noenter.launched" ] || { : > "$t/noenter.launched"; exec "$realtmux" "\$@"; }
  echo "tmux: send-keys refused (test)" >&2; exit 1; fi ;; esac
exec "$realtmux" "\$@"
EOS
chmod +x "$t/bin/tmux"
rs_claude_copy bashcopy "$t/real/claude"
# the fake's behaviour, read from $t/how at launch:
#   never  the prompt, no event          trust  the folder-trust prompt
#   quit   SessionStart and the prompt, then exits when the brief's text arrives, before any event for it
#   idle   SessionStart and the prompt, then no event (a brief sent to it never fires UserPromptSubmit)
#   busy   as idle, but its status file says busy (a turn running), so start's paste takes the queued path
#   busyok as busy, then fires UserPromptSubmit once the brief's text arrives
#   update as idle, with Claude Code's "Update installed" notice, so start restarts it; it ignores /exit
cat > "$t/fake.sh" <<EOS
case "\${1:-}" in
  --version) echo "9.9.9 (fake)"; exit 0 ;;
  auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit 0 ;;
esac
read -r how < "$t/how"
now=\$(date +%s)
case \$how in
  never) printf '❯ \n\n  ⏸ manual mode on\n' ;;
  trust) printf 'Do you trust the files in this folder?\n\n ❯ 1. Yes, I trust this folder\n' ;;
  quit) echo "\$now SessionStart" >> "\$RS_EVENTS"; printf '❯ \n\n  ⏸ manual mode on\n'
        read -r _; exit 1 ;;
  idle) echo "\$now SessionStart" >> "\$RS_EVENTS"; printf '❯ \n\n  ⏸ manual mode on\n' ;;
  update) echo "\$now SessionStart" >> "\$RS_EVENTS"; printf '  ✓ Update installed · Restart to apply\n❯ \n\n  ⏸ manual mode on\n' ;;
  busy|busyok) echo "\$((now - 1)) SessionStart" >> "\$RS_EVENTS"
        f=\${RS_EVENTS%.events}.status
        printf 'state=busy\nwritten=%s\nprompts=0\npid=%s\nseq=1\nend=1\n' "\$now" "\$\$" > "\$f"
        printf '❯ \n\n  ⏸ manual mode on\n'
        [ "\$how" = busy ] || { read -r _; echo "\$(date +%s) UserPromptSubmit" >> "\$RS_EVENTS"; } ;;
esac
sleep 600   # hold: keeps the fake, named claude, alive as a session
EOS
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake.sh"
rs() { "$here/remote-session" "$@"; }
gone() { ! "$realtmux" has-session -t "=rs-$1" 2>/dev/null; }
# run <name> <how> [start args...]: start with that fake; sets rc, err (stderr) and last (its last line)
run() { local n=$1; echo "$2" > "$t/how"; shift 2
  rs start "$n" run --mode default --no-remote-control "$@" >"$t/out" 2>"$t/err"; rc=$?
  err=$(cat "$t/err"); last=$(tail -n 1 "$t/err"); }
lastis() { [ "$last" = "remote-session: start-left: $1" ]; }
cleanup() { rm -f "$t/nokill" "$t/noenter" "$t/noenter.launched"; rs stop "$1" >/dev/null 2>&1; "$realtmux" kill-session -t "=rs-$1" 2>/dev/null; true; }

echo "== no event ever: exit 5, start-left: none, no session left"
REMOTE_SESSION_START_WAIT=10 run never never
[ "$rc" = 5 ] && ok "exit 5" || bad "exit $rc: $err"
lastis none && ok "the last stderr line is start-left: none" || bad "last line: '$last'"
[ "$(grep -c 'start-left:' <<<"$err")" = 1 ] && ok "one start-left line" || bad "start-left lines: $(grep -c 'start-left:' <<<"$err")"
gone never && ok "no rs-never session" || bad "rs-never is still running"
cleanup never

echo "== the folder-trust arm: stopped, start-left: none"
run trusted trust
[ "$rc" = 5 ] && grep -q 'folder-trust' <<<"$err" && ok "exit 5 at the trust prompt" || bad "exit $rc: $err"
lastis none && ok "last line start-left: none" || bad "last line: '$last'"
gone trusted && ok "no rs-trusted session" || bad "rs-trusted is still running"
cleanup trusted

echo "== claude exits before the brief's event: stopped, start-left: none"
run quits quit "do the thing"
[ "$rc" = 5 ] && grep -q 'claude exited' <<<"$err" && ok "exit 5, claude exited" || bad "exit $rc: $err"
lastis none && ok "last line start-left: none" || bad "last line: '$last'"
gone quits && ok "no rs-quits session" || bad "rs-quits is still running"
cleanup quits

echo "== the stop itself fails: start-left: running"
: > "$t/nokill"
run stuck trust
[ "$rc" = 5 ] && lastis running && ok "exit 5, last line start-left: running" || bad "exit $rc, last line '$last': $err"
gone stuck && bad "rs-stuck is gone, though kill-session was made to fail" || ok "rs-stuck is still up, as the line says"
cleanup stuck

echo "== the update restart can't stop the session it made: start-left: running"
: > "$t/nokill"
run upd update
[ "$rc" = 5 ] && grep -q "couldn't stop rs-upd to restart it" <<<"$err" && lastis running && ok "exit 5, the restart's failed kill, start-left: running" || bad "exit $rc, last '$last': $err"
gone upd && bad "rs-upd is gone, though kill-session was made to fail" || ok "rs-upd is still up, as the line says"
cleanup upd

echo "== a brief that never shows UserPromptSubmit or a turn: not exit 0"
run briefbusy busy "do the thing"
[ "$rc" != 0 ] && ok "exit $rc, not 0" || bad "exit 0 with no event: $(cat "$t/out")"
grep -q "sent while busy, but the prompt wasn't seen to go in within 30s" <<<"$err" && ok "the failure line says why" || bad "no busy-brief line: $err"
lastis none && ok "last line start-left: none" || bad "last line: '$last'"
gone briefbusy && ok "no rs-briefbusy session" || bad "rs-briefbusy is still running"
cleanup briefbusy

echo "== a brief into a busy session whose UserPromptSubmit does come: exit 0"
run briefok busyok "do the thing"
[ "$rc" = 0 ] && grep -q 'sent the prompt' "$t/out" && ok "exit 0, sent the prompt" || bad "exit $rc: $err"
cleanup briefok

echo "== a slash-command brief into a busy session: exit 0, as before"
run slashbusy busy /help
[ "$rc" = 0 ] && ok "exit 0" || bad "exit $rc: $err"
cleanup slashbusy

echo "== a slash-command brief with no UserPromptSubmit: still exit 0"
run slash idle /help
[ "$rc" = 0 ] && ok "exit 0" || bad "exit $rc: $err"
grep -q 'start-left' <<<"$err" && bad "a start-left line on success: $err" || ok "no start-left line on success"
cleanup slash

echo "== a slash command whose Enter tmux can't send fails, on the idle and the busy path"
for how in idle busy; do
  rm -f "$t/noenter.launched"; : > "$t/noenter"
  run "slash$how-ne" "$how" /help
  rm -f "$t/noenter" "$t/noenter.launched"
  [ "$rc" = 5 ] && grep -q "couldn't send its Enter" <<<"$err" && lastis none && ok "$how: exit 5, the failed Enter, start-left: none" || bad "$how: exit $rc, last '$last': $err"
  gone "slash$how-ne" && ok "$how: no rs-slash$how-ne session" || bad "$how: rs-slash$how-ne is still running"
  cleanup "slash$how-ne"
done

echo "== ssh fails after the host ran: start-left: unknown"
cp "$t/bin/ssh" "$t/ssh-ok"
printf '#!/usr/bin/env bash\nbash -c "${@: -1}" >/dev/null 2>&1\nexit 255\n' > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
run sshdrop idle
[ "$rc" = 5 ] && ok "exit 5" || bad "exit $rc: $err"
lastis unknown && ok "last line start-left: unknown" || bad "last line: '$last'"
[ "$(grep -c 'start-left:' <<<"$err")" = 1 ] && ok "one start-left line" || bad "start-left lines: $err"
cleanup sshdrop
printf '#!/usr/bin/env bash\nexit 127\n' > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
run noshell idle
[ "$rc" = 127 ] && lastis unknown && ok "a host shell that ends 127: exit 127 as before, start-left: unknown" || bad "exit $rc, last '$last': $err"
# a host reads its body with bash -s, as ssh runs it: under set -u an unset name ends that shell with 1
printf '#!/usr/bin/env bash\nbash -s <<<"set -u; echo \\$nope"\n' > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
run unbound idle
[ "$rc" = 1 ] && grep -q unbound <<<"$err" && lastis unknown && ok "a host set -u abort: exit 1 as before, start-left: unknown" || bad "exit $rc, last '$last': $err"
printf '#!/usr/bin/env bash\necho "remote-session: start-left: none" >&2\nexit 255\n' > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
run fwd idle
[ "$rc" = 5 ] && grep -q 'ssh to fake-host failed' <<<"$err" && lastis none && [ "$(grep -c 'start-left:' <<<"$err")" = 1 ] \
  && ok "the host's line, then ssh 255: exit 5, one start-left line, last, with the host's value" || bad "exit $rc, last '$last': $err"
printf '#!/usr/bin/env bash\necho "remote-session: start-left: none" >&2\necho "rm: cannot remove lock: Permission denied" >&2\nexit 5\n' > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
run late idle
[ "$rc" = 5 ] && grep -q 'cannot remove lock' <<<"$err" && lastis none && [ "$(grep -c 'start-left:' <<<"$err")" = 1 ] \
  && ok "a line the host prints after its own start-left (a lock's removal error): start-left is still the one last line" || bad "exit $rc, last '$last': $err"
cp "$t/ssh-ok" "$t/bin/ssh"
cleanup noshell

echo "== a refusal before anything is made: start-left: none, and the running one is left alone"
run dup idle; run dup idle
[ "$rc" = 5 ] && grep -q 'already running' <<<"$err" && lastis none && ok "already running: exit 5, start-left: none" || bad "exit $rc, last '$last': $err"
gone dup && bad "the first rs-dup was stopped by the second start" || ok "the first rs-dup is still running"
cleanup dup

echo "== a bad session name: exit 5, start-left: none"
run Bad-Name idle
[ "$rc" = 5 ] && grep -q 'lowercase slug' <<<"$err" && lastis none && ok "exit 5, the slug refusal, start-left: none" || bad "exit $rc, last '$last': $err"

echo "== a session of that name appears between the check and new-session: not ours, left alone"
: > "$t/nonew"
run raced idle
rm -f "$t/nonew"
[ "$rc" = 5 ] && grep -q "couldn't make the tmux session" <<<"$err" && lastis none && ok "exit 5, couldn't make it, start-left: none" || bad "exit $rc, last '$last': $err"
gone raced && bad "start stopped a rs-raced session it didn't make" || ok "the other rs-raced is still running"
cleanup raced

echo "== a caller refusal before any host call (no lib/ beside the script): start-left: none"
mkdir -p "$t/plug/bin" "$t/plug/.claude-plugin"; cp "$here/remote-session" "$t/plug/bin/"; cp "$here/../.claude-plugin/plugin.json" "$t/plug/.claude-plugin/"
"$t/plug/bin/remote-session" start nolib run --mode default --no-remote-control >"$t/out" 2>"$t/err"; rc=$?; last=$(tail -n 1 "$t/err")
[ "$rc" = 5 ] && grep -q "can't find its lib/" "$t/err" && lastis none && ok "exit 5, lib/ named, start-left: none" || bad "exit $rc, last '$last': $(cat "$t/err")"
"$t/plug/bin/remote-session" idle nolib >"$t/out" 2>"$t/err"; rc=$?
[ "$rc" = 5 ] && ! grep -q 'start-left' "$t/err" && ok "another command's refusal there has no start-left line" || bad "idle: exit $rc: $(cat "$t/err")"

echo "== the prompt can't be read from stdin: start-left: none"
# stdin is a directory, so cat fails (a closed stdin is no good: the next file opened takes fd 0, and cat reads it)
rs start nostdin run --mode default --no-remote-control - <"$t" >"$t/out" 2>"$t/err"; rc=$?; last=$(tail -n 1 "$t/err")
[ "$rc" != 0 ] && [ "$rc" != 64 ] && lastis none && ok "exit $rc, start-left: none" || bad "exit $rc, last '$last': $(cat "$t/err")"
gone nostdin && ok "no rs-nostdin session" || bad "rs-nostdin is running"

echo "== the entry fails before its config is read (HOME and XDG_CONFIG_HOME unset): exit 1, start-left: none"
# /bin/bash is 3.2 on a Mac, even when the runner's bash is Homebrew's newer one.
for caller_bash in "$BASH" /bin/bash; do
  env -u HOME -u XDG_CONFIG_HOME "$caller_bash" "$here/remote-session" start nohome run --mode default --no-remote-control >"$t/out" 2>"$t/err"; rc=$?; last=$(tail -n 1 "$t/err")
  [ "$rc" = 1 ] && lastis none && [ "$(grep -c 'start-left:' "$t/err")" = 1 ] && ok "$caller_bash: exit 1 as before, one start-left line, last: none" || bad "$caller_bash: exit $rc, last '$last': $(cat "$t/err")"
done
gone nohome && ok "no rs-nohome session" || bad "rs-nohome is running"

echo "== a usage error (64) carries no start-left line"
rs start bad run --no-remote-control >"$t/out" 2>"$t/err"; rc=$?
[ "$rc" = 64 ] && ! grep -q 'start-left' "$t/err" && ok "exit 64, no line" || bad "exit $rc: $(cat "$t/err")"

rs_summary
