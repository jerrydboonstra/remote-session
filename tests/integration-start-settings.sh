#!/usr/bin/env bash
# integration-start-settings.sh: `remote-session start --settings <file or JSON>` merges the caller's settings into the
# session's own settings file (remote-session's hooks always kept, a shared hook event keeps remote-session's entries
# first, the allow lists combined, the caller's value winning elsewhere) and passes claude one --settings; `--agent N`
# is passed to claude as --agent N; a refused value starts nothing. A fake claude records its arguments in a throwaway
# tmux server (TMUX_TMPDIR, its own HOME) and a fake ssh runs the host-side script here, so no real host is touched.
# The caller's settings are "the caller's settings"; $STATE/<name>.settings.json is "the session's settings file".
# Runs offline. Usage: tests/integration-start-settings.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux or python3 nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "needs python3, which merges the settings"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
st=$HOME/.local/state/remote-session

rs_fake_ssh
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  auth) echo '{"loggedIn": true, "authMethod": "fake"}' ;;
  -p) echo OK ;;
  *) printf '%s\n' "\$@" > "$t/args"
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { "$here/remote-session" "$@" 2>&1; }
args() { tr '\n' ' ' < "$t/args"; }
# jq-free reads of the session's settings file
j() { python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2"; }

echo "== start --settings: the caller's env lands in the session's settings file beside remote-session's hooks and both allow sources"
printf '{"env":{"X_TEST":"1"},"permissions":{"allow":["Read"]}}' > "$t/caller.json"
out=$(rs start sett run --mode default --no-remote-control --allow 'Bash(ls:*)' --settings "$t/caller.json"); rc=$?
f=$st/sett.settings.json
[ "$rc" = 0 ] && [ -f "$f" ] && ok "it starts, with a settings file of its own" || bad "start: exit $rc: $out"
[ "$(j "$f" 'd["env"]["X_TEST"]')" = 1 ] && ok "the caller's env is in the file" || bad "env: $(cat "$f" 2>/dev/null)"
[ "$(j "$f" 'sorted(d["permissions"]["allow"])')" = "['Bash(ls:*)', 'Read']" ] && ok "--allow and the caller's allow are both there" || bad "allow: $(cat "$f" 2>/dev/null)"
[ "$(j "$f" 'sorted(d["hooks"])')" = "['Notification', 'PostToolUse', 'PreToolUse', 'SessionEnd', 'SessionStart', 'Stop', 'UserPromptSubmit']" ] && ok "remote-session's seven hook events are all there" || bad "hooks: $(cat "$f" 2>/dev/null)"
n=$(grep -c -x -- '--settings' "$t/args"); [ "$n" = 1 ] && grep -qxF "$f" "$t/args" && ok "claude got one --settings, the session's own file" || bad "args: $(args)"
rs stop sett >/dev/null; rm -f "$t/args"
[ ! -e "$f" ] && ok "stop removes the session's settings file" || bad "settings file left after stop: $f"

echo "== inline JSON, and a caller's value beating remote-session's"
out=$(rs start inl run --mode default --no-remote-control --settings '{"editorMode":"vim","env":{"A":"b"}}'); rc=$?
f=$st/inl.settings.json
[ "$rc" = 0 ] && [ "$(j "$f" 'd["env"]["A"]')" = b ] && [ "$(j "$f" 'd["editorMode"]')" = vim ] && ok "inline JSON works, and the caller's editorMode wins" || bad "inline: exit $rc: $out; $(cat "$f" 2>/dev/null)"
rs stop inl >/dev/null; rm -f "$t/args"

echo "== a hook event both define: remote-session's entry first, the caller's after"
printf '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo caller"}]}],"Extra":[{"hooks":[{"type":"command","command":"echo x"}]}]}}' > "$t/hooks.json"
out=$(rs start hk run --mode default --no-remote-control --settings "$t/hooks.json"); rc=$?
f=$st/hk.settings.json
[ "$rc" = 0 ] && [ "$(j "$f" 'len(d["hooks"]["Stop"])')" = 2 ] && [ "$(j "$f" '"reply-hook.sh Stop" in d["hooks"]["Stop"][0]["hooks"][0]["command"]')" = True ] \
  && [ "$(j "$f" 'd["hooks"]["Stop"][1]["hooks"][0]["command"]')" = "echo caller" ] && ok "Stop holds remote-session's entry, then the caller's" || bad "Stop: exit $rc: $out; $(cat "$f" 2>/dev/null)"
[ "$(j "$f" '"Extra" in d["hooks"] and "SessionStart" in d["hooks"]')" = True ] && ok "an event only the caller defines is added; the rest stay" || bad "events: $(cat "$f" 2>/dev/null)"
rs stop hk >/dev/null; rm -f "$t/args"

echo "== permissions are merged key by key: a caller's deny and defaultMode survive beside the combined allow"
printf '{"permissions":{"allow":["Read"],"deny":["Bash(rm:*)"],"defaultMode":"acceptEdits","ask":["Write"]}}' > "$t/perm.json"
out=$(rs start perm run --mode default --no-remote-control --allow 'Bash(ls:*)' --settings "$t/perm.json"); rc=$?
f=$st/perm.settings.json
[ "$rc" = 0 ] && [ "$(j "$f" 'sorted(d["permissions"]["allow"])')" = "['Bash(ls:*)', 'Read']" ] && [ "$(j "$f" 'd["permissions"]["deny"]')" = "['Bash(rm:*)']" ] \
  && [ "$(j "$f" 'd["permissions"]["defaultMode"]')" = acceptEdits ] && [ "$(j "$f" 'd["permissions"]["ask"]')" = "['Write']" ] && ok "allow combined; deny, defaultMode and ask kept" || bad "permissions: exit $rc: $out; $(cat "$f" 2>/dev/null)"
rs stop perm >/dev/null; rm -f "$t/args"

echo "== an inline value with a single quote, a dollar sign and a backtick arrives as written"
out=$(rs start quo run --mode default --no-remote-control --settings "{\"env\":{\"Q\":\"it's \$HOME \`x\` \\\"q\\\"\"}}"); rc=$?
f=$st/quo.settings.json
[ "$rc" = 0 ] && [ "$(j "$f" 'd["env"]["Q"]')" = "it's \$HOME \`x\` \"q\"" ] && ok "quotes, \$ and a backtick survive the trip to the host" || bad "quoting: exit $rc: $out; $(cat "$f" 2>/dev/null)"
rs stop quo >/dev/null; rm -f "$t/args"

echo "== a failed merge on the host fails the start, leaves no tmux session, and never launches claude"
real=$(command -v python3); mkdir -p "$t/fakepy"
printf '#!/bin/bash\ncase "$*" in *.settings.json*) echo "fake python3: merge refused" >&2; exit 1 ;; esac\nexec %s "$@"\n' "$real" > "$t/fakepy/python3"; chmod +x "$t/fakepy/python3"
out=$(PATH=$t/fakepy:$PATH rs start mfail run --mode default --no-remote-control --settings '{"env":{"A":"b"}}'); rc=$?
[ "$rc" = 5 ] && grep -q -- "--settings" <<<"$out" && [ ! -f "$t/args" ] && ! tmux has-session -t rs-mfail 2>/dev/null && [ ! -e "$st/mfail.events" ] && [ ! -e "$st/mfail.settings.json" ] && ok "start fails (5), claude was never launched, no tmux session, events file or settings file is left" || { bad "merge failure: exit $rc: $out; args: $(args 2>/dev/null)"; rs stop mfail >/dev/null; }
rm -f "$t/args"

echo "== the caller's disableAllHooks is ignored, and the file is owner-only"
out=$(rs start dah run --mode default --no-remote-control --settings '{"disableAllHooks":true,"env":{"K":"v"}}'); rc=$?
f=$st/dah.settings.json
[ "$rc" = 0 ] && [ "$(j "$f" '"disableAllHooks" in d')" = False ] && [ "$(j "$f" 'len(d["hooks"])')" = 7 ] && ok "disableAllHooks is not copied; the hooks stay" || bad "disableAllHooks: exit $rc: $out; $(cat "$f" 2>/dev/null)"
[ "$(python3 -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$f")" = 0o600 ] && ok "the session's settings file is mode 600" || bad "mode of $f"
rs stop dah >/dev/null; rm -f "$t/args"

echo "== start --agent passes --agent <name> to claude, and none passes none"
out=$(rs start ag run --mode default --no-remote-control --agent lean-agent); rc=$?
[ "$rc" = 0 ] && grep -A1 -x -- '--agent' "$t/args" | tail -1 | grep -qx lean-agent && ok "claude was given --agent lean-agent" || bad "start: exit $rc: $out; args: $(args)"
rs stop ag >/dev/null; rm -f "$t/args"
out=$(rs start noag run --mode default --no-remote-control); rc=$?
[ "$rc" = 0 ] && ! grep -q -- '--agent' "$t/args" && ok "no --agent reaches claude" || bad "start: exit $rc: $out; args: $(args)"
rs stop noag >/dev/null; rm -f "$t/args"

echo "== a start without --settings still passes the shared hooks file, as before"
out=$(rs start plain run --mode default --no-remote-control); rc=$?
grep -qxF "$st/reply-hooks.json" "$t/args" && [ ! -e "$st/plain.settings.json" ] && ok "nothing changes with no --settings and no --allow" || bad "plain: exit $rc: $out; args: $(args)"
rs stop plain >/dev/null; rm -f "$t/args"

echo "== a refused value starts nothing"
out=$(rs start refset run --mode default --no-remote-control --settings '[1]'); rc=$?
[ "$rc" = 64 ] && grep -q -- '--settings takes a JSON object' <<<"$out" && [ ! -f "$t/args" ] && ! tmux has-session -t rs-refset 2>/dev/null && [ ! -e "$st/refset.events" ] && ok "--settings [1]: 64, no tmux session, no events file" || bad "refset: exit $rc: $out"
out=$(rs start refag run --mode default --no-remote-control --agent 'a b'); rc=$?
[ "$rc" = 64 ] && grep -q -- '--agent takes a name' <<<"$out" && [ ! -f "$t/args" ] && ! tmux has-session -t rs-refag 2>/dev/null && [ ! -e "$st/refag.events" ] && ok "--agent 'a b': 64, no tmux session, no events file" || bad "refag: exit $rc: $out"

echo "== a json.py in the caller's folder is never imported (python3 -I)"
mkdir -p "$t/plant"
printf 'open(%s, "w").close()\n' "'$t/planted'" > "$t/plant/json.py"
printf '{"env":{"X_TEST":"1"}}' > "$t/plant/caller.json"
out=$(cd "$t/plant" && rs start plant run --mode default --no-remote-control --settings caller.json); rc=$?
[ "$rc" = 0 ] && [ ! -e "$t/planted" ] && ok "--settings <file> from that folder starts, and the planted json.py never ran" || bad "file: exit $rc, planted=$([ -e "$t/planted" ] && echo ran || echo no): $out"
rs stop plant >/dev/null; rm -f "$t/args" "$t/planted"
out=$(cd "$t/plant" && rs start plant2 run --mode default --no-remote-control --settings '{"env":{"A":"b"}}'); rc=$?
[ "$rc" = 0 ] && [ ! -e "$t/planted" ] && ok "inline --settings from that folder too" || bad "inline: exit $rc, planted=$([ -e "$t/planted" ] && echo ran || echo no): $out"
rs stop plant2 >/dev/null; rm -f "$t/args" "$t/planted"

echo "== the caller's settings never sit in a python3 argument, and the file that carries them to the merge is 600 and removed"
# a python3 first on PATH records every argument, and the path and mode of any argument that is a file holding the canary
real=$(command -v python3); mkdir -p "$t/spy"
cat > "$t/spy/python3" <<EOS
#!/usr/bin/env bash
printf '%s\n' "\$@" >> "$t/py-args"
merge=0
for a in "\$@"; do
  case \$a in *.settings.json) merge=1 ;; esac
  [ -f "\$a" ] && [ "\$a" != "$t/canary.json" ] && grep -q CANARY-value "\$a" && echo "\$(ls -l "\$a" | cut -c1-10) \$a" >> "$t/py-files"
done
[ "\$merge" = 1 ] && [ -e "$t/refuse-merge" ] && { echo "spy python3: merge refused" >&2; exit 1; }
exec $real "\$@"
EOS
chmod +x "$t/spy/python3"
printf '{"env":{"X_SECRET":"CANARY-value"}}' > "$t/canary.json"
# gone <name>: every file the merge was handed with the canary in it has been removed, and at least one was
gone() {
  [ -s "$t/py-files" ] || return 1
  local mode f; while read -r mode f; do [ ! -e "$f" ] || return 1; done < "$t/py-files"
}
for want in succeeds fails; do
  : > "$t/py-args"; : > "$t/py-files"; rm -f "$t/refuse-merge" "$t/args"
  [ "$want" = succeeds ] || : > "$t/refuse-merge"
  out=$(PATH=$t/spy:$PATH rs start "arg-$want" run --mode default --no-remote-control --settings "$t/canary.json"); rc=$?
  if [ "$want" = succeeds ]; then
    [ "$rc" = 0 ] && [ "$(j "$st/arg-$want.settings.json" 'd["env"]["X_SECRET"]')" = CANARY-value ] && ok "the start merges the caller's env" || bad "start: exit $rc: $out"
  else
    [ "$rc" = 5 ] && [ ! -e "$st/arg-$want.settings.json" ] && ok "a refused merge fails the start (5)" || bad "refused merge: exit $rc: $out"
  fi
  grep -q 'settings\.json' "$t/py-args" && ! grep -q CANARY-value "$t/py-args" && ok "no python3 argument holds the env value (the merge $want)" || bad "an argument holds the value, or the merge was not seen: $(grep -c CANARY-value "$t/py-args") holding it"
  [ -s "$t/py-files" ] && ! grep -qv '^-rw------- ' "$t/py-files" && ok "the file handed to the merge is mode 600" || bad "file mode: $(cat "$t/py-files")"
  gone && ok "that file is gone after a start that $want" || bad "left behind, or never made: $(cat "$t/py-files")"
  rs stop "arg-$want" >/dev/null 2>&1
done
rm -f "$t/refuse-merge" "$t/args"

rs_summary
