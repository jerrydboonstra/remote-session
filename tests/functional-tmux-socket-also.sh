#!/usr/bin/env bash
# functional-tmux-socket-also.sh: a session that is not on the tmux server remote-session chose is found on a server named in
# the file tmux-socket-also: screen, idle, send, reload and stop act on it, list shows each session's socket, and without the
# file they say it is missing, as before. A name that runs on two of those servers is refused, naming both, and start will not
# make such a pair. The caller's own look for a session on this machine reads the file too. All servers are throwaway
# (TMUX_TMPDIR, its own HOME). Runs offline, on Linux or a Mac. Usage: tests/functional-tmux-socket-also.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
t=$(cd "$(mktemp -d)" && pwd -P)
trap 'rs_tmux_end default alt third extra; rm -rf "$t"' EXIT
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET XDG_CONFIG_HOME
rs_tmux_dir; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/work
cfg=$HOME/.config/remote-session
mkdir -p "$cfg" "$t/work" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
cat > "$HOME/.claude.json" <<JSON
{"hasCompletedOnboarding": true, "projects": {"$t/work": {"hasTrustDialogAccepted": true}}}
JSON
printf '#!/usr/bin/env bash\necho "fake ssh: no host" >&2; exit 255\n' > "$t/bin/ssh"
# a fake claude with a prompt box: it logs a prompt event for a message, says Reloaded for /reload-plugins and ends on /exit.
# The pane's program must read as "claude", so the script runs under a copy of bash with that name
rs_claude_copy bashcopy "$t/real/claude"
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake-claude.sh"
cat > "$t/fake-claude.sh" <<'EOS'
[ "${1:-}" = --version ] && { echo "9.9.9 (fake)"; exit 0; }
echo "$(date +%s) SessionStart" >> "$RS_EVENTS"
bar=────────────────────────────────────────
said=""
draw() { clear; printf '%s\n  ✻ Worked for 2s · done %s\n\n%s\n❯ %s\n%s\n  ⏸ manual mode on\n' "$said" "$(date '+%I:%M %p')" "$bar" "$buf" "$bar"; }
buf=""
draw
while IFS= read -rsn1 ch; do
  if [ -z "$ch" ]; then
    case $buf in
      /exit) echo "$(date +%s) SessionEnd" >> "$RS_EVENTS"; exit 0 ;;
      /reload-plugins) said+="Reloaded: 1 plugin "$'\n' ;;
      *) echo "$(date +%s) UserPromptSubmit" >> "$RS_EVENTS"; said+="got $buf"$'\n'; echo "$(date +%s) Stop" >> "$RS_EVENTS" ;;
    esac
    buf=""
  else buf+=$ch; fi
  draw
done
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# on <socket, or empty for the default server> <tmux session>
on() { tmux ${1:+-L "$1"} has-session -t "=$2" 2>/dev/null; }
# start_on <socket> <name> [start flags]: a session on that server (empty: the default one)
start_on() { local s=$1 n=$2; shift 2; out=$(REMOTE_SESSION_TMUX_SOCKET=$s "$here/remote-session" start "$n" sub --mode default --no-remote-control "$@" 2>&1); rc=$?; }
also() { printf '%s\n' "$@" > "$cfg/tmux-socket-also"; }

echo "== idle distinguishes a hand-started session from a missing name"
check_idle_missing() {
  local name=$1 label=$2
  out=$("$here/remote-session" idle "$name" 2>"$t/err"); rc=$?
  printf '%s\n' "remote-session: no session rs-$name; a tmux session named $name runs on $label, but remote-session didn't start it, so it is left alone" > "$t/expected"
  if [ "$rc" = 4 ] && [ "$out" = missing ] && cmp -s "$t/expected" "$t/err"; then
    ok "idle $name: missing and one explanation naming $label"
  else
    bad "idle $name: exit $rc, stdout: $out, stderr: $(cat "$t/err")"
  fi
}
tmux new-session -d -s fallback 'sleep 600' || exit 2
REMOTE_SESSION_TMUX_SOCKET=unavailable check_idle_missing fallback "tmux's default server"
tmux kill-session -t =fallback || exit 2
also extra alt
tmux -L extra new-session -d -s review 'sleep 600' || exit 2
tmux -L extra new-session -d -s near-extra 'sleep 600' || exit 2
printf '%s\n' "remote-session: no session rs-review; a tmux session named review runs on socket extra, but remote-session didn't start it, so it is left alone" > "$t/expected"
for flag in "" --why; do
  out=$("$here/remote-session" idle review ${flag:+"$flag"} 2>"$t/err"); rc=$?
  expected=missing
  if [ -n "$flag" ]; then expected=$'missing\nsource: screen, no status file'; fi
  if [ "$rc" = 4 ] && [ "$out" = "$expected" ]; then
    ok "idle review $flag: stdout and exit 4"
  else
    bad "idle review $flag: exit $rc, stdout: $out"
  fi
  if cmp -s "$t/expected" "$t/err"; then
    ok "idle review $flag: one explanation on stderr, naming extra"
  else
    bad "idle review $flag: expected the explanation on stderr, got: $(cat "$t/err")"
  fi
done
for name in absent near; do
  out=$("$here/remote-session" idle "$name" 2>"$t/err"); rc=$?
  if [ "$rc" = 4 ] && [ "$out" = missing ] && [ ! -s "$t/err" ]; then
    ok "idle $name: missing without an explanation"
  else
    bad "idle $name: exit $rc, stdout: $out, stderr: $(cat "$t/err")"
  fi
done
tmux -L alt new-session -d -s review 'sleep 600' || exit 2
check_idle_missing review "socket extra"
tmux -L alt new-session -d -s rs-review 'sleep 600' || exit 2
out=$("$here/remote-session" idle review 2>"$t/err"); rc=$?
if [ "$rc" = 4 ] && [ "$out" = missing ] && [ ! -s "$t/err" ]; then
  ok "a later server has rs-review: no claim that it is absent"
else
  bad "later rs-review: exit $rc, stdout: $out, stderr: $(cat "$t/err")"
fi
tmux -L alt kill-session -t =rs-review || exit 2
also unavailable extra
check_idle_missing review "socket extra"
rm -f "$cfg/tmux-socket-also"

echo "== without the file, a session on another server is missing, as before"
start_on alt a
[ "$rc" = 0 ] && on alt rs-a && ok "a session on the server alt" || bad "start on alt: exit $rc: $out"
rs screen a
[ "$rc" = 5 ] && grep -q 'a is missing' <<<"$out" && ok "screen: a is missing" || bad "screen: exit $rc: $out"
rs idle a
[ "$rc" = 4 ] && [ "$out" = missing ] && ok "idle: missing" || bad "idle: exit $rc: $out"
rs send a hello-0
[ "$rc" = 5 ] && grep -q 'a is missing' <<<"$out" && ok "send: a is missing" || bad "send: exit $rc: $out"
rs reload a
[ "$rc" = 5 ] && grep -q 'a is missing' <<<"$out" && ok "reload: a is missing" || bad "reload: exit $rc: $out"

echo "== with it, read, send, reload and stop find the session there"
also '# the second server' alt
rs screen a
[ "$rc" = 0 ] && grep -q 'manual mode on' <<<"$out" && ok "screen reads it" || bad "screen: exit $rc: $out"
rs idle a
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle finds it" || bad "idle: exit $rc: $out"
rs send a hello-1
[ "$rc" = 0 ] && grep -qx sent <<<"$out" && ok "send reaches it" || bad "send: exit $rc: $out"
rs reload a
[ "$rc" = 0 ] && [ "$out" = "a: reloaded" ] && ok "reload reaches it" || bad "reload: exit $rc: $out"
start_on "" b
tmux -L alt new-session -d -s b 'sleep 600' || exit 2
rs idle b
if [ "$rc" = 0 ] && [ "$out" = idle ]; then
  ok "idle b: rs-b takes precedence over b on alt"
else
  bad "idle b: exit $rc: $out"
fi
tmux -L alt kill-session -t =b || exit 2
rs list
[ "$rc" = 0 ] && grep -qx 'a idle (alt socket)' <<<"$out" && grep -qx 'b idle (default socket)' <<<"$out" && ok "list shows each session's socket" || bad "list: exit $rc: $out"
rs start a sub --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q 'a is already running' <<<"$out" && ! on "" rs-a && ok "start refuses a name that runs on an also-socket" || bad "start: exit $rc: $out"
rs stop a
[ "$rc" = 0 ] && grep -q '^stopped a' <<<"$out" && ! on alt rs-a && on "" rs-b && ok "stop ends it there, and no other" || bad "stop: exit $rc: $out"

echo "== a --tmux-name session is found there too"
start_on alt c --tmux-name plain-c
rs idle plain-c
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle finds it by its tmux name" || bad "idle plain-c: exit $rc: $out"
rs stop plain-c
[ "$rc" = 0 ] && ! on alt plain-c && ok "stop ends it" || bad "stop plain-c: exit $rc: $out"

echo "== a matching marker on the extra server, without an events file"
start_on alt marked --tmux-name plain-marked
if [ "$rc" != 0 ] || [ ! -s "$HOME/.local/state/remote-session/plain-marked.plain" ]; then
  echo "could not set up plain-marked: $out" >&2
  exit 2
fi
rm -f "$HOME/.local/state/remote-session/plain-marked.events" || exit 2
out=$("$here/remote-session" idle plain-marked 2>"$t/err"); rc=$?
if [ "$rc" = 4 ] && [ "$out" = missing ] && [ ! -s "$t/err" ]; then
  ok "idle: a matching marker rules out a hand-started session"
else
  bad "idle plain-marked: exit $rc, stdout: $out, stderr: $(cat "$t/err")"
fi
out=$("$here/remote-session" stop plain-marked 2>"$t/err"); rc=$?
if [ "$rc" = 0 ] && [ "$out" = "plain-marked was not running" ] && [ ! -s "$t/err" ] && on alt plain-marked; then
  ok "stop: a matching marker rules out a hand-started session"
else
  bad "stop plain-marked: exit $rc, stdout: $out, stderr: $(cat "$t/err")"
fi
tmux -L alt kill-session -t =plain-marked || exit 2

echo "== a session someone made by hand on the also-socket is left alone"
: > "$HOME/.local/state/remote-session/hand.events"
tmux -L alt new-session -d -s rs-hand "sleep 600"
rs stop hand
on alt rs-hand && ok "stop leaves it running" || bad "stop ended a hand-made session: $out"

echo "== a name on two servers is refused, naming both"
rm -f "$cfg/tmux-socket-also"
start_on alt d; start_on "" d
on alt rs-d && on "" rs-d && ok "the same name on two servers" || bad "couldn't make the pair: $out"
also alt
for c in "screen d" "idle d" "send d hello-2" "reload d" "stop d"; do
  rs $c
  [ "$rc" = 5 ] && grep -qF 'd runs on more than one tmux server (default and alt)' <<<"$out" && ok "$c: refused (5), names default and alt" || bad "$c: exit $rc: $out"
done
on alt rs-d && on "" rs-d && ok "both still run" || bad "one of the two was ended"
tmux kill-session -t =rs-d; tmux -L alt kill-session -t =rs-d

echo "== the chosen socket and an also-socket name one server: counted once"
export REMOTE_SESSION_TMUX_SOCKET=alt
start_on alt e
rs idle e
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "not refused as two" || bad "idle e: exit $rc: $out"
rs stop e
unset REMOTE_SESSION_TMUX_SOCKET

echo "== a bad name in the file"
also '../etc'
rs list
[ "$rc" = 64 ] && grep -q 'tmux-socket-also' <<<"$out" && ok "refused (64), naming the file" || bad "list: exit $rc: $out"

echo "== the caller's own look on this machine reads the file"
also third
start_on third f
echo some-host > "$cfg/host"
out=$(env -u REMOTE_SESSION_HOST "$here/remote-session" idle f 2>&1); rc=$?
[ "$rc" = 0 ] && grep -qx idle <<<"$out" && grep -q 'runs on this machine' <<<"$out" && ok "idle f acts here, on the also-socket" || bad "idle f with a host file: exit $rc: $out"

rs_summary
