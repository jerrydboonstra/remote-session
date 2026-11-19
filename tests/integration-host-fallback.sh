#!/usr/bin/env bash
# integration-host-fallback.sh: a pane on a caller's server has no REMOTE_SESSION_HOST (the scrub drops it), so remote-session reads the host file.
# When that names a remote host, a command about an existing session (screen, idle, send, stop, reload <name>) still
# reaches a session remote-session started on this machine, and says on stderr that it acted here; a session only on
# the remote host, one here that remote-session didn't start (no events file, or a stale one under an owner's own pane),
# an explicit REMOTE_SESSION_HOST and every start still go to the remote host; the look here starts no python3. Two throwaway tmux servers on a caller's
# socket name stand in for this machine and the remote one (a fake ssh runs the host-side script under the remote's own
# HOME and TMUX_TMPDIR). Runs offline. Usage: tests/integration-host-fallback.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway servers this test runs in"; exit 2; }
RS=$(cd "$(dirname "$0")/.." && pwd)/bin/remote-session
rs_tmpdir
# both throwaway servers end with the test, and nothing else does
trap 'rs_tmux_end shared default; TMUX_TMPDIR=$t/rtmux rs_tmux_end shared; rm -rf "$t"' EXIT
# as in a pane on a caller's server: the server's socket name reaches it, REMOTE_SESSION_HOST doesn't (the scrub drops it)
unset TMUX REMOTE_SESSION_HOST REMOTE_SESSION_RUNS REMOTE_SESSION_MODEL
export HOME=$t/home XDG_CONFIG_HOME=$t/home/.config PATH=$t/bin:$PATH
R=$t/rhome RT=$t/rtmux; rs_tmux_dir; rs_tmux_dir "$RT" --no-export
# after rs_tmux_dir, which drops a caller's socket name
export REMOTE_SESSION_TMUX_SOCKET=shared
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$XDG_CONFIG_HOME/remote-session" \
  "$R/runs" "$R/.local/state/remote-session" "$t/bin"
echo farhost > "$XDG_CONFIG_HOME/remote-session/host"
# the fake ssh: logs the host-side command (the script's first line, "set -- <sock> <cmd> <name> ..."), then runs it as
# the remote host would, under the remote's HOME and tmux server
cat > "$t/bin/ssh" <<EOS
#!/usr/bin/env bash
body=\$(cat); printf '%s\n' "\${body%%\$'\n'*}" >> "$t/ssh-log"
HOME=$R TMUX_TMPDIR=$RT exec bash -c "\${@: -1}" <<<"\$body"
EOS
chmod +x "$t/bin/ssh"

# session <here|there> <name> <text> [noevents|noscrub]: a pane that prints <text> and waits, as remote-session would
# have started it (rs-<name>, an events file, a start command that opens with its scrub), on this machine's caller-named server
# or the remote's; noevents leaves out the events file, noscrub the scrub (an owner's own pane under a stale events file)
session() {
  local home=$HOME tmp=$TMUX_TMPDIR scrub="unset \$(env | awk '/^RS_TEST_NONE=/ {print \$1}'); "
  [ "$1" = there ] && home=$R tmp=$RT; [ "${4:-}" = noscrub ] && scrub=""
  TMUX_TMPDIR=$tmp tmux -L shared new-session -d -s "rs-$2" -x 120 -y 20 "${scrub}printf '%s\n' '$3'; exec sleep 600"
  [ "${4:-}" = noevents ] || echo "$(date +%s) SessionStart" > "$home/.local/state/remote-session/$2.events"
  # wait until the pane has drawn its text, so a read never races the shell
  local i=0; until TMUX_TMPDIR=$tmp tmux -L shared capture-pane -p -t "=rs-$2:" 2>/dev/null | grep -qF "$3"; do
    i=$((i + 1)); [ "$i" -lt 100 ] || { echo "rs-$2 never drew $3"; exit 2; }; sleep 0.1; done   # poll
}
session here near NEAR-HERE
session there far FAR-THERE
session here both BOTH-HERE
session there both BOTH-THERE
session here owner OWNER-HERE noevents
session here stale STALE-HERE noscrub
session there stale STALE-THERE
run() { : > "$t/ssh-log"; out=$("$RS" "$@" 2>"$t/err"); rc=$?; err=$(cat "$t/err"); }
sshed() { grep -q " $1 $2\( \|$\)" "$t/ssh-log"; }

echo "== a session on this machine, with the host file naming another host"
run screen near
[ "$rc" = 0 ] && grep -q NEAR-HERE <<<"$out" && ok "screen reaches a session on this machine" || bad "screen near: exit $rc: $out $err"
[ ! -s "$t/ssh-log" ] && ok "and makes no ssh call" || bad "it called ssh: $(cat "$t/ssh-log")"
grep -q 'near runs on this machine, so this acts on it here, not on farhost' <<<"$err" && ok "stderr says it acted here, not on farhost" || bad "no note on stderr: $err"
[[ $out != *"runs on this machine"* ]] && ok "the note stays off stdout" || bad "the note is on stdout: $out"
run idle near
[ "$rc" != 4 ] && [ "$rc" != 5 ] && [ "$out" != missing ] && ok "idle finds it (not missing): $out" || bad "idle near: exit $rc: $out $err"
grep -q 'near runs on this machine' <<<"$err" && ok "idle says so on stderr too" || bad "idle gave no note: $err"
run send near "hello"
[ ! -s "$t/ssh-log" ] && [[ $err != *missing* ]] && grep -q 'near runs on this machine' <<<"$err" \
  && ok "send goes to it here too (whatever it then says of a pane that isn't Claude: $(tail -1 <<<"$err"))" || bad "send near: exit $rc: $err; ssh: $(cat "$t/ssh-log")"

echo "== what still goes to the host"
run screen far
[ "$rc" = 0 ] && grep -q FAR-THERE <<<"$out" && sshed screen far && ok "a session only on farhost is read there" || bad "screen far: exit $rc: $out $err"
[ -z "$err" ] && ok "with no note" || bad "a note for a remote session: $err"
run idle owner
sshed idle owner && ok "a session here that remote-session didn't start (no events file) is looked for on farhost" || bad "idle owner stayed here: exit $rc: $out $err"
run stop stale
sshed stop stale && TMUX_TMPDIR=$t/tmux tmux -L shared has-session -t =rs-stale 2>/dev/null \
  && ok "an owner's own rs-stale under a stale events file is left alone: stop goes to farhost" || bad "stop stale acted here: exit $rc: $out $err; ssh: $(cat "$t/ssh-log")"
REMOTE_SESSION_HOST=farhost run screen both
[ "$rc" = 0 ] && grep -q BOTH-THERE <<<"$out" && ok "REMOTE_SESSION_HOST=farhost reaches farhost's session of a name both have" || bad "explicit host: exit $rc: $out $err"

echo "== a name on both"
run screen both
grep -q BOTH-HERE <<<"$out" && grep -q 'set REMOTE_SESSION_HOST=farhost to reach farhost' <<<"$err" \
  && ok "the one here wins, and stderr says how to reach farhost's" || bad "screen both: exit $rc: $out $err"

echo "== a start still goes to the host"
run start both sub --mode default --no-remote-control "hi"
sshed start both && ok "start both goes to farhost, though a session of that name runs here" || bad "start both: exit $rc: $(cat "$t/ssh-log") $err"
run start newone sub --mode default --no-remote-control "hi"
sshed start newone && ok "start newone goes to farhost" || bad "start newone: $(cat "$t/ssh-log") $err"
TMUX_TMPDIR=$t/tmux tmux -L shared has-session -t =rs-newone 2>/dev/null && bad "a session started here" || ok "and nothing started on this machine"

echo "== a --tmux-name session here"
# start --tmux-name pl names the tmux session pl and leaves a marker holding its id and creation time
TMUX_TMPDIR=$t/tmux tmux -L shared new-session -d -s pl -x 120 -y 20 "unset \$(env | awk '/^RS_TEST_NONE=/ {print \$1}'); printf '%s\n' PLAIN-HERE; exec sleep 600"
echo "$(date +%s) SessionStart" > "$HOME/.local/state/remote-session/pl.events"
TMUX_TMPDIR=$t/tmux tmux -L shared display-message -p -t =pl: '#{session_id} #{session_created}' > "$HOME/.local/state/remote-session/pl.plain"
i=0; until TMUX_TMPDIR=$t/tmux tmux -L shared capture-pane -p -t =pl: 2>/dev/null | grep -q PLAIN-HERE; do i=$((i + 1)); [ "$i" -lt 100 ] || break; sleep 0.1; done   # poll
run screen pl
[ "$rc" = 0 ] && grep -q PLAIN-HERE <<<"$out" && [ ! -s "$t/ssh-log" ] && ok "screen pl reaches the --tmux-name session here by its marker" || bad "screen pl: exit $rc: $out $err; ssh: $(cat "$t/ssh-log")"

echo "== a session here from before the socket was set, on the default server"
TMUX_TMPDIR=$t/tmux tmux new-session -d -s rs-old -x 120 -y 20 "unset \$(env | awk '/^RS_TEST_NONE=/ {print \$1}'); printf '%s\n' OLD-HERE; exec sleep 600"
echo "$(date +%s) SessionStart" > "$HOME/.local/state/remote-session/old.events"
i=0; until TMUX_TMPDIR=$t/tmux tmux capture-pane -p -t =rs-old: 2>/dev/null | grep -q OLD-HERE; do i=$((i + 1)); [ "$i" -lt 100 ] || break; sleep 0.1; done   # poll
run screen old
[ "$rc" = 0 ] && grep -q OLD-HERE <<<"$out" && [ ! -s "$t/ssh-log" ] && ok "screen old reaches rs-old on this machine's default server" || bad "screen old: exit $rc: $out $err; ssh: $(cat "$t/ssh-log")"

echo "== an owner's rs-shad on the socket's server hides ours on the default one, as sess sees it"
TMUX_TMPDIR=$t/tmux tmux -L shared new-session -d -s rs-shad -x 120 -y 20 "printf '%s\n' SHAD-OWNER; exec sleep 600"
TMUX_TMPDIR=$t/tmux tmux new-session -d -s rs-shad -x 120 -y 20 "unset \$(env | awk '/^RS_TEST_NONE=/ {print \$1}'); printf '%s\n' SHAD-OURS; exec sleep 600"
echo "$(date +%s) SessionStart" > "$HOME/.local/state/remote-session/shad.events"
run idle shad
sshed idle shad && [[ $err != *"runs on this machine"* ]] && ok "idle shad goes to farhost: the session sess would name here is the owner's" || bad "idle shad acted here: exit $rc: $out $err"

echo "== the look here starts no python3"
# canon reaches python3 where realpath has no -m (a Mac): a realpath that refuses -m and a python3 that logs the HOME it
# ran under stand in for one, so a python3 from this machine's side logs $HOME, and farhost's side logs its own
rp=$(command -v realpath) py=$(command -v python3)
if [ -n "$rp" ] && [ -n "$py" ]; then
  printf '#!/usr/bin/env bash\n[ "${1:-}" = -m ] && exit 1\nexec %q "$@"\n' "$rp" > "$t/bin/realpath"
  printf '#!/usr/bin/env bash\necho "$HOME" >> %q\nexec %q "$@"\n' "$t/py-log" "$py" > "$t/bin/python3"
  chmod +x "$t/bin/realpath" "$t/bin/python3"; : > "$t/py-log"
  run idle far
  sshed idle far && ! grep -qx "$HOME" "$t/py-log" && ok "idle far looks here with no python3, then asks farhost" || bad "idle far: exit $rc: $err; python3 ran under: $(sort -u "$t/py-log" | tr '\n' ' ')"
  rm -f "$t/bin/realpath" "$t/bin/python3"
else bad "this host has no realpath or python3 to stand in for"; fi

echo "== reload <name> and stop"
run reload near
[ ! -s "$t/ssh-log" ] && ok "reload near stays here" || bad "reload near called ssh: $(cat "$t/ssh-log")"
run stop near
[ ! -s "$t/ssh-log" ] && ! TMUX_TMPDIR=$t/tmux tmux -L shared has-session -t =rs-near 2>/dev/null && ok "stop near ends the session here" || bad "stop near: exit $rc: $out $err; ssh: $(cat "$t/ssh-log")"
TMUX_TMPDIR=$RT tmux -L shared has-session -t =rs-far 2>/dev/null && ok "and farhost's sessions are untouched" || bad "rs-far is gone"

rs_summary
