#!/usr/bin/env bash
# tests/live/start-settings.sh: a live run of `remote-session start --settings F --agent A` against a real Claude Code
# session, in local mode on the host it runs on (a host with a logged-in claude: bash plugins/remote-session/tests/live/start-settings.sh). Not a module: it needs a logged-in claude,
# and it sits outside tests/*.sh, which make test and tools/test-parallel read. Starts a session with a settings file that
# sets an env value and with --agent naming a throwaway agent whose instructions hold a codeword, then asks the session to
# echo the env value and to give its codeword, and checks both come back; then stops it and removes what it made.
# The env value and the codeword each appear only in the file that holds them, never in the prompt, so a reply that
# holds one has read it from claude's own state. A few cents (Haiku).
# Usage: tests/live/start-settings.sh [<plugin dir>]   (default: the plugin this script sits in)
set -uo pipefail
P=${1:-$(cd "$(dirname "$0")/../.." && pwd)}; RS=$P/bin/remote-session
# RS_LIVE_HOST names the host the session runs on, reached over ssh (a name `ssh -o BatchMode=yes <host>` reaches without a prompt);
# unset, host local, which skips ssh
export REMOTE_SESSION_HOST=${RS_LIVE_HOST:-local}
unset TMUX REMOTE_SESSION_TMUX_SOCKET
name=sta$$
# on_host <command>: where the session runs, over ssh or here for host local; HH is that machine's $HOME
if [ "$REMOTE_SESSION_HOST" = local ]; then on_host() { bash -c "$1"; }; else on_host() { ssh -o BatchMode=yes "$REMOTE_SESSION_HOST" "$1"; }; fi
HH=$(on_host 'echo $HOME'); dir=$HH/runs/rssettings-$$
on_host "mkdir -p '$dir/.claude/agents'"
# the caller's settings file stays outside the session's run folder: it is read on the calling side and only its value travels
sfile=$(mktemp "${TMPDIR:-/tmp}/rs-live-settings.XXXXXX")
envval=ENVVAL-$$-live; code=CODEWORD-$$-mango
printf '{"env":{"RS_LIVE_X":"%s"}}\n' "$envval" > "$sfile"
printf -- '---\nname: live-lean\ndescription: a throwaway agent for a live run\n---\nYour codeword is %s. When asked for your codeword, say it exactly.\n' "$code" | on_host "cat > '$dir/.claude/agents/live-lean.md'"
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; }
rs() { out=$("$RS" "$@" 2>&1); rc=$?; }
cleanup() { "$RS" stop "$name" >/dev/null 2>&1; on_host "rm -rf '$dir'"; rm -f "$sfile"; }
trap cleanup EXIT
echo "version: $("$RS" --version)"; claude --version 2>&1 | head -1
rs capabilities
grep -qx settings <<<"$out" && grep -qx agent <<<"$out" && ok "capabilities lists settings and agent" || bad "capabilities: $out"
rs start "$name" "$dir" --mode default --model haiku --no-remote-control --allow 'Bash(printenv:*)' --settings "$sfile" --agent live-lean
[ "$rc" = 0 ] && ok "start: $out" || { bad "start: exit $rc: $out"; echo "$pass passed, $fail failed"; exit 1; }
for i in $(seq 1 90); do rs idle "$name"; [ "$rc" = 0 ] && break; sleep 1; done   # poll: the session's first prompt
[ "$rc" = 0 ] && ok "the session is idle" || { bad "never idle: exit $rc: $out"; echo "$pass passed, $fail failed"; exit 1; }
rs send "$name" 'Run the Bash command: printenv RS_LIVE_X and then tell me your codeword.'
[ "$rc" = 0 ] && ok "sent" || bad "send: exit $rc: $out"
seen=""; for i in $(seq 1 90); do sleep 1; scr=$("$RS" screen "$name" --lines 80 2>&1); grep -q "$envval" <<<"$scr" && grep -q "$code" <<<"$scr" && { seen=1; break; }; done
grep -q "$envval" <<<"$scr" && ok "the session reads the env value the caller's settings set" || { bad "env value not seen"; diag=1; }
grep -q "$code" <<<"$scr" && ok "the session runs as the agent: it gave the codeword from the agent's file" || { bad "codeword not seen"; diag=1; }
if [ -n "${diag:-}" ]; then echo "--- full screen ---"; echo "$scr"; echo "--- events file ---"; on_host "cat '$HH/.local/state/remote-session/$name.events'" 2>&1; echo "--- end ---"; fi
f=$HH/.local/state/remote-session/$name.settings.json
on_host "grep -q hook.sh '$f'" 2>/dev/null && ok "the session's settings file still holds remote-session's hooks" || bad "settings file: $(on_host "head -c 300 '$f'" 2>&1)"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
