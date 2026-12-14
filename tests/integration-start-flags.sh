#!/usr/bin/env bash
# integration-start-flags.sh: the launcher arguments `remote-session start` takes from a caller such as a pair launcher:
# Remote Control is off unless --remote-control is passed, --title names the session in it, and --with-plugin, a deprecated alias, merges the plugin named in the host's config file (with-plugin) into the folder's
# .claude/settings.local.json (it warns on stderr, and a refused start leaves no file); and every session starts with prompt suggestions off. A fake claude records its arguments
# in a throwaway tmux server (TMUX_TMPDIR, its own HOME) and a fake ssh runs the host-side script here, so no real
# host, session or network is touched.
# Runs offline. Usage: tests/integration-start-flags.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL XDG_CONFIG_HOME; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
# the session's login shell (bash -l) must still find the fake claude
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
# the fake claude's version counts as one live.sh passed on, so start adds no version warning to the output the checks below read
echo "9.9.9 (fake)" > "$HOME/.local/state/remote-session/live-passed-version"

rs_fake_ssh
# a fake claude: as a session it records its arguments, logs the SessionStart event the hooks would and draws a prompt and a mode line
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  *) echo "\${RS_STATUS-unset}" > "$t/rsstatus"
     printf '%s\n' "\$@" > "$t/args"; echo "\${CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION-unset}" > "$t/suggest"
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     # with $t/slow the prompt comes up 2s after SessionStart, and a line typed before then is recorded as early (read -t
     # takes whole seconds, which is all bash 3.2 offers)
     [ ! -e "$t/slow" ] || ! read -t 2 -r early || echo early >> "$t/order"
     printf '❯ \n\n  ⏸ manual mode on\n'
     if [ -e "$t/slow" ]; then
       echo drawn >> "$t/order"; read -r line; echo typed >> "$t/order"; printf '%s\n' "\$line" > "$t/typed"
       echo "\$(date +%s) UserPromptSubmit" >> "\$RS_EVENTS"
     fi
     exec sleep 600 ;;
esac
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { "$here/remote-session" "$@" 2>&1; }
after() { grep -A1 -x -- "$1" "$t/args" 2>/dev/null | tail -1; }   # the argument after $1

echo '== explicit --cli claude preserves the default launch line byte for byte'
for cli in default explicit; do
  opts=(); [ "$cli" != explicit ] || opts=(--cli claude)
  out=$(rs start parity run --mode default --model demo --no-remote-control ${opts[@]+"${opts[@]}"}); rc=$?
  [ "$rc" = 0 ] && ok "$cli Claude launch" || bad "$cli: exit $rc: $out"
  cp "$t/args" "$t/$cli.args"
  tmux -u capture-pane -p -J -S - -t '=rs-parity:' | awk 'index($0, "RS_EVENTS=") { sub(/^.*RS_EVENTS=/, "RS_EVENTS="); print; exit }' > "$t/$cli.launch"
  rs stop parity >/dev/null
done
cmp -s "$t/default.args" "$t/explicit.args" && [ -s "$t/default.launch" ] && cmp -s "$t/default.launch" "$t/explicit.launch" \
  && ok 'default and explicit Claude launch bytes match' || bad 'explicit --cli claude changed the launch'

echo "== --remote-control turns it on, and --title names the session in Remote Control"
out=$(rs start titled run --mode default --remote-control --title "Session A · lead · my-project"); rc=$?
[ "$rc" = 0 ] && [ "$(after --remote-control)" = "Session A · lead · my-project" ] && ok "--remote-control gets the title" || bad "start: exit $rc: $out; args: $(tr '\n' ' ' 2>/dev/null < "$t/args")"
rs stop titled >/dev/null; rm -f "$t/args"
out=$(rs start plain run --mode default --remote-control); rc=$?
[ "$rc" = 0 ] && [ "$(after --remote-control)" = fake-host-plain ] && ok "without it, <host>-<name> as before" || bad "start: exit $rc: $out"
rs stop plain >/dev/null; rm -f "$t/args"

echo "== by default no --remote-control reaches claude, over ssh and in local mode (a session started for a probe or test sends the owner no \"ready\" notice)"
for h in fake-host local; do
  rm -f "$t/args"
  out=$(REMOTE_SESSION_HOST=$h rs start dflt run --mode default --title "Session A · lead · my-project"); rc=$?
  [ "$rc" = 0 ] && [ -s "$t/args" ] && ! grep -q -- '--remote-control' "$t/args" && ! grep -q 'remote control:' <<<"$out" \
    && ok "no --remote-control reaches claude by default (host $h)" || bad "host $h: exit $rc: $out; args: $(tr '\n' ' ' 2>/dev/null < "$t/args")"
  REMOTE_SESSION_HOST=$h rs stop dflt >/dev/null; rm -f "$t/args"
done

echo "== --no-remote-control is still accepted, and does nothing"
for h in fake-host local; do
  rm -f "$t/args"
  out=$(REMOTE_SESSION_HOST=$h rs start norc run --mode default --no-remote-control --title "Session A · lead · my-project"); rc=$?
  [ "$rc" = 0 ] && [ -s "$t/args" ] && ! grep -q -- '--remote-control' "$t/args" \
    && ok "no --remote-control reaches claude (host $h)" || bad "host $h: exit $rc: $out; args: $(tr '\n' ' ' 2>/dev/null < "$t/args")"
  REMOTE_SESSION_HOST=$h rs stop norc >/dev/null; rm -f "$t/args"
done

echo "== --with-plugin is a deprecated alias: the plugin named in the host's with-plugin file goes into the folder's settings.local.json"
cfgdir=$HOME/.config/remote-session; mkdir -p "$cfgdir"
dep="--with-plugin is deprecated and goes in a later release; name the plugin in the folder's .claude/settings.local.json instead"
nop="no plugin named in ~/.config/remote-session/with-plugin; starting without one"
# rsx <args>: start with stdout and stderr apart, in $t/out and $t/err; the exit status is in $rcx
rsx() { "$here/remote-session" "$@" >"$t/out" 2>"$t/err"; rcx=$?; }
cnt() { grep -cF -- "$2" "$1" 2>/dev/null || true; }
for h in fake-host local; do
  export REMOTE_SESSION_HOST=$h; f=$HOME/runs/wp-$h/.claude/settings.local.json
  rm -f "$cfgdir/with-plugin"; rm -rf "$HOME/runs/wp-$h"
  echo "  -- host $h: (a) the file names a plugin, settings.local.json already has another key"
  mkdir -p "$HOME/runs/wp-$h/.claude"; echo '{"model":"opus","enabledPlugins":{"other@mk":true}}' > "$f"
  echo 'test-plugin@test-mk' > "$cfgdir/with-plugin"
  rsx start wpa "wp-$h" --mode default --no-remote-control --with-plugin
  [ "$rcx" = 0 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d["enabledPlugins"]=={"other@mk":True,"test-plugin@test-mk":True} and d["model"]=="opus" else 1)' "$f" 2>/dev/null \
    && ok "(a) exit 0, the id is merged and every earlier key kept ($h)" || bad "(a) $h: exit $rcx: $(cat "$t/err"); file: $(cat "$f" 2>/dev/null)"
  [ "$(cnt "$t/err" "$dep")" = 1 ] && [ "$(cnt "$t/out" deprecated)" = 0 ] && ok "(a) the deprecation line is on stderr once, and stdout has none ($h)" || bad "(a) $h: stderr: $(cat "$t/err"); stdout: $(cat "$t/out")"
  rs stop wpa >/dev/null; rm -f "$t/args"
  echo "  -- host $h: again, nothing changes when the id is already there"
  before=$(cat "$f"); rsx start wpa "wp-$h" --mode default --no-remote-control --with-plugin
  [ "$rcx" = 0 ] && [ "$(cat "$f")" = "$before" ] && ok "(a) a second start leaves the file as it was ($h)" || bad "(a2) $h: exit $rcx; file: $(cat "$f")"
  rs stop wpa >/dev/null; rm -f "$t/args"
  echo "  -- host $h: (b) no config file"
  rm -f "$cfgdir/with-plugin"; rm -rf "$HOME/runs/wp-$h"
  rsx start wpb "wp-$h" --mode default --no-remote-control --with-plugin
  [ "$rcx" = 0 ] && [ ! -e "$f" ] && [ "$(cnt "$t/err" "$dep")" = 1 ] && [ "$(cnt "$t/err" "$nop")" = 1 ] && [ "$(cnt "$t/out" "$nop")" = 0 ] \
    && ok "(b) exit 0, both lines on stderr, no settings file ($h)" || bad "(b) $h: exit $rcx; stderr: $(cat "$t/err"); file: $(cat "$f" 2>/dev/null)"
  rs stop wpb >/dev/null; rm -f "$t/args"
  echo "  -- host $h: (c) a start without the flag"
  echo 'test-plugin@test-mk' > "$cfgdir/with-plugin"; rm -rf "$HOME/runs/wp-$h"
  rsx start wpc "wp-$h" --mode default --no-remote-control
  [ "$rcx" = 0 ] && [ ! -e "$f" ] && ! grep -qiE 'deprecated|plugin' "$t/err" "$t/out" && ok "(c) nothing new is printed and no settings file is written ($h)" || bad "(c) $h: exit $rcx; stderr: $(cat "$t/err"); stdout: $(cat "$t/out")"
  rs stop wpc >/dev/null; rm -f "$t/args"
done
export REMOTE_SESSION_HOST=fake-host

echo "== --with-plugin: a malformed with-plugin file, or an unreadable settings.local.json, warns and changes nothing"
f=$HOME/runs/wp-d/.claude/settings.local.json; rm -rf "$HOME/runs/wp-d"
for bad_id in 'no-at-sign' 'a@b c' 'a@b;touch /tmp/x' $'a@b\nc@d' ''; do
  printf '%s\n' "$bad_id" > "$cfgdir/with-plugin"; rm -rf "$HOME/runs/wp-d"
  rsx start wpd wp-d --mode default --no-remote-control --with-plugin
  [ "$rcx" = 0 ] && [ ! -e "$f" ] && [ "$(cnt "$t/err" "$dep")" = 1 ] && ok "(d) exit 0, no file written for the id '$(printf %s "$bad_id" | head -1)'" || bad "(d) id '$bad_id': exit $rcx; stderr: $(cat "$t/err"); file: $(cat "$f" 2>/dev/null)"
  rs stop wpd >/dev/null; rm -f "$t/args"
done
echo 'test-plugin@test-mk' > "$cfgdir/with-plugin"; rm -rf "$HOME/runs/wp-e"; f=$HOME/runs/wp-e/.claude/settings.local.json
mkdir -p "$HOME/runs/wp-e/.claude"; printf '{"model": "opus",' > "$f"; sum=$(cksum < "$f")
rsx start wpe wp-e --mode default --no-remote-control --with-plugin
[ "$rcx" = 0 ] && [ "$(cksum < "$f")" = "$sum" ] && [ "$(cnt "$t/err" "$dep")" = 1 ] && [ "$(wc -l < "$t/err")" -ge 2 ] && ok "(e) exit 0, an invalid settings.local.json is left byte for byte and a warning follows" || bad "(e) exit $rcx; stderr: $(cat "$t/err"); file: $(cat "$f")"
rs stop wpe >/dev/null; rm -f "$t/args"
printf '[1,2]' > "$f"; sum=$(cksum < "$f"); rsx start wpe wp-e --mode default --no-remote-control --with-plugin
[ "$rcx" = 0 ] && [ "$(cksum < "$f")" = "$sum" ] && ok "(e) a settings.local.json that is JSON but not an object is left alone too" || bad "(e) not an object: exit $rcx; file: $(cat "$f")"
rs stop wpe >/dev/null; rm -f "$t/args"

echo "== --with-plugin with --workspace: the merge runs in the worktree, after it exists"
base=$HOME/wsbase; rm -rf "$base" "$cfgdir/bases"; git init -q "$base" && git -C "$base" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init && printf '%s\n' "$base" > "$cfgdir/bases"
echo 'test-plugin@test-mk' > "$cfgdir/with-plugin"
rsx start wpf "$base" --mode default --no-remote-control --workspace provider-worktree --with-plugin
wf=$base/.claude/worktrees/wpf/.claude/settings.local.json
[ "$rcx" = 0 ] && grep -q 'test-plugin@test-mk' "$wf" 2>/dev/null && [ ! -e "$base/.claude/settings.local.json" ] && ok "(f) the id is merged in the worktree's folder, not the base" || bad "(f) exit $rcx; stderr: $(cat "$t/err"); file: $(cat "$wf" 2>/dev/null)"
rs stop wpf >/dev/null; rm -f "$t/args" "$cfgdir/bases"

echo "== --with-plugin reads the host's config folder where XDG_CONFIG_HOME puts it"
mkdir -p "$t/xdg/remote-session"; echo 'xdg-plugin@xdg-mk' > "$t/xdg/remote-session/with-plugin"; rm -rf "$HOME/runs/wp-x"
XDG_CONFIG_HOME=$t/xdg rsx start wpx wp-x --mode default --no-remote-control --with-plugin
grep -q 'xdg-plugin@xdg-mk' "$HOME/runs/wp-x/.claude/settings.local.json" 2>/dev/null && [ "$rcx" = 0 ] && ok "the id comes from \$XDG_CONFIG_HOME/remote-session/with-plugin" || bad "xdg: exit $rcx; stderr: $(cat "$t/err")"
rs stop wpx >/dev/null; rm -f "$t/args"

echo "== --with-plugin on a refused start leaves no settings.local.json behind"
rm -rf "$HOME/runs/wp-g" /nonexistent-wp-g
rsx start wpg /nonexistent-wp-g/sub --mode default --no-remote-control --with-plugin
[ "$rcx" = 5 ] && grep -q "is outside" "$t/err" && [ ! -e /nonexistent-wp-g ] && ! tmux has-session -t rs-wpg 2>/dev/null && ok "(g) a folder outside home and the runs folder is refused (exit $rcx), and nothing is written" || bad "(g) exit $rcx; stderr: $(cat "$t/err")"
rm -f "$cfgdir/with-plugin"

echo "== prompt suggestions are off, so no dim suggested prompt sits in the box a caller reads"
rm -f "$t/args" "$t/suggest"
for allow in "" "Bash(make test)"; do
  out=$(rs start sugg run --mode default --no-remote-control ${allow:+--allow "$allow"}); rc=$?
  set="$(after --settings)"
  [ "$rc" = 0 ] && grep -q '"promptSuggestionEnabled":false' "$set" 2>/dev/null && ok "the settings file says promptSuggestionEnabled false${allow:+ (with --allow)}" \
    || bad "start${allow:+ --allow}: exit $rc: $out; settings: $(cat "$set" 2>/dev/null)"
  [ "$(cat "$t/suggest" 2>/dev/null)" = false ] && ok "claude runs with CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false${allow:+ (with --allow)}" \
    || bad "CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION: $(cat "$t/suggest" 2>/dev/null)"
  rs stop sugg >/dev/null; rm -f "$t/args" "$t/suggest"
done

echo "== --resume starts the same session on an earlier conversation, with no prompt"
id=0b1f2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d
for h in fake-host local; do
  rm -f "$t/args" "$t/suggest"
  out=$(REMOTE_SESSION_HOST=$h rs start resu run --mode default --resume "$id"); rc=$?
  set="$(after --settings)"
  [ "$rc" = 0 ] && [ "$(after --resume)" = "$id" ] && [ "$(after --permission-mode)" = default ] && grep -q '"promptSuggestionEnabled":false' "$set" 2>/dev/null \
    && [ "$(cat "$t/suggest" 2>/dev/null)" = false ] && ! grep -q -- '--remote-control' "$t/args" \
    && ok "claude gets --resume <id> beside the mode, the settings file and suggestions off (host $h)" || bad "host $h: exit $rc: $out; args: $(tr '\n' ' ' 2>/dev/null < "$t/args")"
  [ "$(tr '\n' ' ' < "$t/args")" = "--resume $id --permission-mode default --settings $set --plugin-dir $HOME/.local/state/remote-session/mod " ] && ok "the whole claude line is pinned (host $h)" || bad "claude line: $(tr '\n' ' ' < "$t/args")"
  REMOTE_SESSION_HOST=$h rs stop resu >/dev/null; rm -f "$t/args"
done
out=$(rs start resu2 run --mode default --model haiku --resume "$id"); rc=$?
[ "$rc" = 0 ] && [ "$(after --resume)" = "$id" ] && [ "$(after --model)" = haiku ] && ok "a model and --resume together" || bad "start: exit $rc: $out"
rs stop resu2 >/dev/null; rm -f "$t/args"
out=$(rs start resu4 run --mode default --model haiku --advisor opus --resume "$(printf %s "$id" | tr a-f A-F)"); rc=$?
[ "$rc" = 0 ] && [ "$(after --advisor)" = opus ] && [ "$(after --resume)" = "$id" ] && ok "--advisor and --resume together, and an upper-case id is passed in lower case" || bad "start: exit $rc: $out; args: $(tr '\n' ' ' 2>/dev/null < "$t/args")"
rs stop resu4 >/dev/null; rm -f "$t/args"

echo "== a prompt given with --resume is sent once the session is idle, as it is on any start"
touch "$t/slow"; rm -f "$t/order" "$t/typed"
out=$(rs start resu5 run --mode default --resume "$id" "carry on with the review"); rc=$?
[ "$rc" = 0 ] && [ "$(after --resume)" = "$id" ] && ok "start --resume with a prompt succeeds" || bad "start: exit $rc: $out"
[ "$(tr '\n' ' ' < "$t/order" 2>/dev/null)" = "drawn typed " ] && ok "nothing was waiting in the input when the prompt was drawn, and the text was typed once" || bad "order: $(tr '\n' ' ' 2>/dev/null < "$t/order")"
grep -qF "carry on with the review" "$t/typed" 2>/dev/null && ok "the session received the prompt text" || bad "typed: $(cat "$t/typed" 2>/dev/null)"
grep -q 'sent the prompt' <<<"$out" && ok "start reports the prompt as sent" || bad "no 'sent the prompt' line: $out"
rs stop resu5 >/dev/null; rm -f "$t/slow" "$t/args"

rs_summary
