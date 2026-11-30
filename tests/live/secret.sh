#!/usr/bin/env bash
# tests/live/secret.sh: a live run of `remote-session start --secret` against a real Claude Code session and a real tackroom, in
# local mode on the host it runs on (a host with a logged-in claude and tackroom: bash tests/live/secret.sh). Not a module: it
# sits outside tests/*.sh, which make test and tools/test-parallel read. The scope is a throwaway one on tackroom's command
# store, set by TACKROOM_* variables on the test's own tmux server, so no config is written and no real credential is read.
# Usage: tests/live/secret.sh [<plugin dir>]   (default: the plugin this script sits in)
set -uo pipefail
P=${1:-$(cd "$(dirname "$0")/../.." && pwd)}; RS=$P/bin/remote-session
export REMOTE_SESSION_HOST=local
unset TMUX
name=sec$$; sock=rssecret$$; dir=$HOME/runs/rssecret-$$; mkdir -p "$dir"
export REMOTE_SESSION_TMUX_SOCKET=$sock
value=throwaway-$$-$RANDOM$RANDOM
printf '%s' "$value" > "$dir.value"
export TACKROOM_RS_LIVE_STORE=command TACKROOM_RS_LIVE_REF="cat $(printf %q "$dir.value")" TACKROOM_RS_LIVE_ENV=RS_LIVE_PROBE
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; }
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }
cleanup() { "$RS" stop "$name" >/dev/null 2>&1; tmux -L "$sock" kill-server >/dev/null 2>&1; rm -rf "$dir" "$dir.value"; }
trap cleanup EXIT
echo "version: $("$RS" --version)"; claude --version 2>&1 | head -1; echo "tackroom status: $(tackroom status 2>&1 | grep '^rs-live ')"
rs start "$name" "$dir" --mode default --model haiku --no-remote-control --secret rs-live --allow 'Bash(printenv RS_LIVE_PROBE)'
[ "$rc" = 0 ] && ok "start: $out" || { bad "start: exit $rc: $out"; echo "$pass passed, $fail failed"; exit 1; }
for i in $(seq 1 90); do rs idle "$name"; [ "$rc" = 0 ] && break; sleep 1; done   # poll: the session's first prompt
[ "$rc" = 0 ] && ok "the session is idle with an empty box" || { bad "never idle: exit $rc: $out"; exit 1; }
rs screen "$name" --lines 100
grep -q 'tackroom run rs-live -- ' <<<"$out" && ! grep -qF "$value" <<<"$out" && ok "the typed line is wrapped and does not hold the value" || bad "screen before the prompt: $out"
ps -A -ww -o args= | grep -vF 'grep' | grep -qF "$value" && bad "the value is in a process's arguments" || ok "the value is in no process's arguments"
rs send "$name" 'Run exactly this shell command and reply with only its output: printenv RS_LIVE_PROBE'
[ "$rc" = 0 ] && ok "send: the prompt works" || bad "send: exit $rc: $out"
for i in $(seq 1 90); do rs screen "$name" --lines 100; grep -qF "$value" <<<"$out" && break; sleep 1; done   # poll: the reply
grep -qF "$value" <<<"$out" && ok "the session sees its variable" || bad "no value on screen after 90s: $(tail -15 <<<"$out")"
for i in $(seq 1 60); do rs idle "$name"; [ "$rc" = 0 ] && break; sleep 1; done   # poll: the turn's end
[ "$rc" = 0 ] && ok "idle after the turn" || bad "idle: exit $rc: $out"
grep -rqF "$value" "$HOME/.local/state/remote-session" && bad "the value is in remote-session's state folder" || ok "the value is not in remote-session's state folder"
rs stop "$name"
[ "$rc" = 0 ] && ok "stop" || bad "stop: exit $rc: $out"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
