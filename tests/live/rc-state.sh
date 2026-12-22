#!/usr/bin/env bash
# tests/live/rc-state.sh: a live run of `rc <name> state` against a real Claude Code session, in local mode on the host it runs on
# (a host with a logged-in claude: bash tests/live/rc-state.sh).
# Not a module: it needs a logged-in claude and a Remote Control login, and it sits outside tests/*.sh. Starts a Haiku session under a
# name unique to the run (a trap stops it on any exit), then runs and prints each command with its output and exit: rc on, state (on,
# exit 0), rc off, state (off, exit 1), stop, and a last check that the session is gone (state says missing, exit 4).
# Usage: tests/live/rc-state.sh [<plugin dir>]   (default: the plugin this script sits in)
# shellcheck disable=SC2015  # "cond && ok || bad": ok only echoes and counts, so bad never runs after it
set -uo pipefail
P=${1:-$(cd "$(dirname "$0")/../.." && pwd)}; RS=$P/bin/remote-session
export REMOTE_SESSION_HOST=local
unset TMUX REMOTE_SESSION_TMUX_SOCKET
name=rcst$$; dir=$HOME/runs/rsrcstate-$$; mkdir -p "$dir"
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; "$RS" screen "$name" --lines 30 2>/dev/null | sed 's/^/    screen | /'; }
# rs <args>: run remote-session, print the command, its output and its exit
rs() { out=$("$RS" "$@" 2>&1); rc=$?; echo "\$ remote-session $* -> exit $rc: $out"; }
cleanup() { "$RS" stop "$name" >/dev/null 2>&1; rm -rf "$dir"; }
trap cleanup EXIT
echo "version: $("$RS" --version)"; claude --version 2>&1 | head -1
rs start "$name" "$dir" --mode default --model haiku --no-remote-control
[ "$rc" = 0 ] && ok "start (model haiku)" || { bad "start: exit $rc"; echo "$pass passed, $fail failed"; exit 1; }
for i in $(seq 1 90); do out=$("$RS" idle "$name" 2>&1); [ "$out" = idle ] && break; sleep 1; done   # poll: the session's first prompt
[ "$out" = idle ] && ok "the session is idle with an empty box" || { bad "never idle: $out"; exit 1; }
# rc on --title types /rename and /remote-control; neither may add a user turn. /rename goes first by send, so the screen
# it leaves and the count after it can be read
ev=$HOME/.local/state/remote-session/$name.events
submits() { grep -c ' UserPromptSubmit$' "$ev" 2>/dev/null || true; }
n0=$(submits)
rs send "$name" "/rename rcstate-pre"
[ "$rc" = 0 ] || { bad "send /rename: exit $rc"; exit 1; }
sleep 3
echo "screen after /rename:"; "$RS" screen "$name" --lines 30 2>&1 | sed 's/^/    screen | /'
rs rc "$name" state
[ "$rc" = 1 ] && [ "$out" = off ] && ok "after /rename the screen reads off" || bad "state after /rename: exit $rc: $out"
n1=$(submits)
rs rc "$name" on --title rcstate-live
[ "$rc" = 0 ] && ok "rc on" || { bad "rc on failed"; exit 1; }
sleep 5
n2=$(submits)
[ "$n0" = "$n1" ] && [ "$n1" = "$n2" ] && ok "UserPromptSubmit count unchanged: $n0, $n1, $n2" || bad "UserPromptSubmit count: $n0, $n1, $n2"
"$RS" screen "$name" --lines 0 2>/dev/null | grep -q '─.*rcstate-live' && ok "the prompt bar shows the title" || bad "no title on the prompt bar"
# the transcript: no typed user prompt holds the title; a slash command's own records don't count
found=$(python3 -I - "$HOME/.claude/projects" "$dir" rcstate-live <<'PY'
import glob, json, os, re, sys
root, cwd, title = sys.argv[1:]
files = glob.glob(os.path.join(root, re.sub(r'[^A-Za-z0-9]', '-', os.path.realpath(cwd)), '*.jsonl'))
hits = 0
for f in files:
    for line in open(f, errors='replace'):
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if r.get('type') != 'user' or r.get('isMeta'):
            continue
        c = r.get('message', {}).get('content')
        text = c if isinstance(c, str) else ''.join(b.get('text', '') for b in c or [] if isinstance(b, dict))
        if title in text and not re.match(r'\s*<(command-|local-command-)', text):
            hits += 1
print(f'{len(files)} {hits}')
PY
)
[ "${found%% *}" -gt 0 ] 2>/dev/null && [ "${found##* }" = 0 ] && ok "no typed prompt holds the title (${found%% *} transcript file)" || bad "transcript check (files hits): $found"
rs rc "$name" state
[ "$rc" = 0 ] && [ "$out" = on ] && ok "state prints on, exit 0" || bad "state after on: exit $rc: $out"
rs rc "$name" off
[ "$rc" = 0 ] && ok "rc off" || { bad "rc off failed"; exit 1; }
rs rc "$name" state
[ "$rc" = 1 ] && [ "$out" = off ] && ok "state prints off, exit 1" || bad "state after off: exit $rc: $out"
rs stop "$name"
[ "$rc" = 0 ] && ok "stop" || bad "stop: exit $rc"
rs rc "$name" state
[ "$rc" = 4 ] && [ "$out" = missing ] && ok "the session is gone: state prints missing, exit 4" || bad "state after stop: exit $rc: $out"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
