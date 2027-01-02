#!/usr/bin/env bash
# Codex startup, exact argv and folder boundary checks, against an offline TUI peer.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
for mode in auto default plan; do
  rs start "$mode" demo --cli codex --mode "$mode"
  [ "$rc" = 0 ] && ok "$mode starts" || bad "$mode: $rc: $out"
  [ -f "$state/$mode.events" ] && ok "$mode creates its events file on a fresh host" || bad "$mode events file missing"
  [ -f "$t/log/$mode/status_path" ] && [ "$(cat "$t/log/$mode/status_path")" = "$state/$mode.status" ] \
    && ok "$mode carries its status path" || bad "$mode status path missing"
  if [ -f "$t/log/$mode/argv" ]; then
    python3 - "$t/log/$mode/argv" "$mode" "$HOME/runs/demo" <<'PY'
import json, sys
a = json.load(open(sys.argv[1])); mode, folder = sys.argv[2:]
expected = ['--no-daemon', '-C', folder]
expected += ['--approve-for-me'] if mode == 'auto' else ['-s', 'read-only' if mode == 'plan' else 'workspace-write', '-a', 'on-request']
if mode != 'auto': expected += ['-c', 'approvals_reviewer="user"']
expected += ['-c', 'projects={"' + folder + '"={trust_level="trusted"}}', '-c', 'check_for_update_on_startup=false']
assert a == expected, (a, expected)
PY
    [ "$?" = 0 ] && ok "$mode exact argv" || bad "$mode argv"
  else bad "$mode never reached fake Codex"; fi
  stopped "$mode"
done
mkdir -p "$HOME/extra" "$HOME/.ssh" "$HOME/.codex/worktrees/x" "$HOME/.config/remote-session" "$HOME/.local/state/remote-session"
ln -s "$HOME/.ssh" "$HOME/link"
for path in "$HOME" "$HOME/.ssh" "$HOME/link" "$HOME/.codex" "$HOME/.config" "$HOME/.config/remote-session" "$HOME/missing" "$HOME/.codex/worktrees/x" "$HOME/.local/state/remote-session"; do
  rs start bad demo --cli codex --mode auto --add-dir "$path"
  [ "$rc" = 5 ] && grep -q -- '--add-dir' <<<"$out" && ! tmux has-session -t =rs-bad 2>/dev/null \
    && ok "protected/missing extra folder refused before pane" || bad "extra $path: $rc: $out"
done
# A final newline in a resolved target must be rejected, not silently trimmed into another existing folder.
mkdir -p "$HOME/runs/tail" "$HOME/runs/"$'tail\n'
ln -s "$HOME/runs/"$'tail\n' "$HOME/tail-alias"
for which in start extra; do
  args=(demo --add-dir "$HOME/tail-alias"); [ "$which" != start ] || args=("$HOME/tail-alias")
  rs start tail "${args[@]}" --cli codex --mode auto
  [ "$rc" = 5 ] && grep -q control <<<"$out" && ! tmux has-session -t '=rs-tail' 2>/dev/null \
    && ok 'canonical trailing newline is refused before launch' || bad "trailing newline: $rc: $out"
done
special=$HOME/$'space \' " \\ folder'; mkdir -p "$special"
export REMOTE_SESSION_MODEL=claude-default
rs start quoted "$special" --cli codex --mode auto --model demo-model --effort low --add-dir "$HOME/extra" --network
[ "$rc" = 0 ] && ok 'quoted folder starts' || bad "quoted: $rc: $out"
if [ -f "$t/log/quoted/argv" ]; then
python3 - "$t/log/quoted/argv" "$special" "$HOME/extra" <<'PY'
import json, sys
a = json.load(open(sys.argv[1])); folder, extra = sys.argv[2:]
assert a[a.index('-C') + 1] == folder
assert a[a.index('-m') + 1] == 'demo-model'
assert a[a.index('--add-dir') + 1] == extra
assert 'model_reasoning_effort="low"' in a
assert 'sandbox_workspace_write.network_access=true' in a
quoted = '"' + folder.replace('\\', '\\\\').replace('"', '\\"') + '"'
assert 'projects={' + quoted + '={trust_level="trusted"}}' in a
PY
[ "$?" = 0 ] && ok 'all quoted values reach Codex unchanged' || bad 'quoted argv'
else bad 'quoted Codex never ran'; fi
stopped quoted
echo '== provider worktree gets launch-only trust for itself and writable access to its shared git folder'
mkdir -p "$HOME/repo"
git -C "$HOME/repo" init -q
printf '.claude/worktrees/\n' > "$HOME/repo/.gitignore"
git -C "$HOME/repo" add .gitignore
git -C "$HOME/repo" -c user.name=demo -c user.email=demo@example.invalid commit -qm fixture
rs start linked "$HOME/repo" --cli codex --mode auto --workspace provider-worktree --add-dir "$HOME/repo/.git"
[ "$rc" = 0 ] && ok 'Codex worktree starts' || bad "worktree: $rc: $out"
if [ -f "$t/log/linked/argv" ]; then
  python3 - "$t/log/linked/argv" "$HOME/repo" <<'PY'
import json, sys
a = json.load(open(sys.argv[1])); base = sys.argv[2]
folder = base + '/.claude/worktrees/linked'
assert a[a.index('-C') + 1] == folder
assert a[a.index('--add-dir') + 1] == base + '/.git'
assert 'projects={"' + folder + '"={trust_level="trusted"}}' in a
assert 'projects={"' + base + '"={trust_level="trusted"}}' not in a
PY
  [ "$?" = 0 ] && ok 'only the resulting worktree is trusted' || bad 'worktree argv/trust'
else bad 'worktree never reached Codex'; fi
stopped linked
# Resolve a linked workspace parent before any worktree or pane is made.
for target in "$state" "$t/outside"; do
  mkdir -p "$target"
  rm -rf "$HOME/repo/.claude/worktrees"
  ln -s "$target" "$HOME/repo/.claude/worktrees"
  rs start forbidden "$HOME/repo" --cli codex --mode auto --workspace provider-worktree
  [ "$rc" = 5 ] && [ ! -e "$target/forbidden" ] && ! tmux has-session -t '=rs-forbidden' 2>/dev/null \
    && ok 'canonical workspace parent refused before creation' || bad "workspace boundary: $rc: $out"
done
rm "$HOME/repo/.claude/worktrees"

started ignored
if [ -f "$t/log/ignored/argv" ]; then
  grep -q claude-default "$t/log/ignored/argv" && bad 'Claude model default leaked' || ok 'Claude model default ignored'
fi
stopped ignored
unset REMOTE_SESSION_MODEL
printf 'claude-file-default\n' > "$HOME/.config/remote-session/model"
started filedefault
if [ -f "$t/log/filedefault/argv" ]; then
  grep -q claude-file-default "$t/log/filedefault/argv" && bad 'Claude model file leaked' || ok 'Claude model file ignored'
fi
stopped filedefault

echo model-retirement > "$t/how"
rs start retired demo --cli codex --mode auto
[ "$rc" = 5 ] && grep -qF "codex stopped at a model retirement notice. Pass --model or change the default model in Codex's configuration" <<<"$out" \
  && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] && [ ! -s "$t/log/retired/keys" ] \
  && [ ! -e "$state/retired.startfail" ] \
  && ok 'model retirement stops startup and leaves the menu unanswered' || bad "model retirement: $rc: $out"

for version in 0.169.0 0.174.0; do
  for screen in alternate normal; do
    # Normal-screen variants are hand-made drawings of alternate-screen capture bytes.
    for kind in ready hooks update trust login exit unknown; do
      echo "$kind $version $screen" > "$t/how"
      start=$(date +%s); rs start demo demo --cli codex --mode auto
      case $kind in
        ready|hooks|update)
          [ "$rc" = 0 ] && ok "$version $screen $kind" || bad "$kind: $rc: $out"
          [ "$kind" != hooks ] || { grep -q '/hooks' <<<"$out" && [ "$(cat "$t/log/demo/keys")" = 3 ] && ok 'hooks skipped without Enter' || bad "hooks keys/warning: $out"; }
          stopped demo ;;
        *) [ "$rc" = 5 ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] && ok "$kind fails cleanly" || bad "$kind: $rc: $out"
          if [ "$kind" = unknown ]; then
            grep -qF "codex showed an unknown screen; saved to $state/demo.startfail" <<<"$out" && [ -s "$state/demo.startfail" ] \
              && ok "$version $screen unknown keeps the original diagnostic" || bad "unknown diagnostic: $out"
          fi
          if [ "$kind" = exit ]; then
            grep -q 'codex exited' <<<"$out" && [ "$(( $(date +%s) - start ))" -lt 10 ] && ok 'instant exit fails promptly with output' || bad "instant exit: $out"
          fi ;;
      esac
    done
  done
done
rs_summary
