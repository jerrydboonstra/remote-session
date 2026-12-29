#!/usr/bin/env bash
# unit-workspace-capabilities.sh: `capabilities` adds the two words workspace and provider-worktree only when the workspace
# setting ($REMOTE_SESSION_WORKSPACE, else the file `workspace` in the config folder) says provider-worktree; any other
# value or none leaves the answer as it was (advisor, agent, clear, clear-save, plugin-dir, rc, rc-state, reload, resume, screen-ghost, secret, settings, start-left, start-names, usage, version, one per line). It needs no host
# and no ssh. Runs offline. Usage: tests/unit-workspace-capabilities.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
src=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
mkdir -p "$t/conf/remote-session"
run() { out=$(env -u REMOTE_SESSION_HOST -u REMOTE_SESSION_WORKSPACE XDG_CONFIG_HOME=$t/conf PATH=/usr/bin:/bin "$@" 2>&1); rc=$?; }
old=$'advisor\nagent\nclear\nclear-save\ncli-codex\ncloud-replies\ncodex-idle\ncodex-send\ncodex-send-busy\ncodex-no-tools\ncodex-preflight\nlogin\nplugin-dir\nrc\nrc-state\nreload\nreply\nresume\nscreen-ghost\nsecret\nsettings\nstart-left\nstart-names\nusage\nversion'
new=$old$'\nworkspace\nprovider-worktree'

echo "== no setting: today's words, one per line, in today's order (a guard)"
run "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$old" ] && ok "unchanged with no setting" || bad "no setting: exit $rc: $out"

echo "== the environment variable"
run env REMOTE_SESSION_WORKSPACE=provider-worktree "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$new" ] && ok "provider-worktree adds workspace and provider-worktree after version" || bad "env set: exit $rc: $out"
run env REMOTE_SESSION_WORKSPACE=other "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$old" ] && ok "any other value leaves the answer unchanged" || bad "env other: exit $rc: $out"

echo "== the file"
echo provider-worktree > "$t/conf/remote-session/workspace"
run "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$new" ] && ok "the file says provider-worktree: the words are added" || bad "file set: exit $rc: $out"
run env REMOTE_SESSION_WORKSPACE=off "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$old" ] && ok "the environment variable wins over the file" || bad "env over file: exit $rc: $out"
run env REMOTE_SESSION_WORKSPACE= "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$new" ] && ok "an empty variable falls back to the file, as the other settings do" || bad "empty env: exit $rc: $out"
echo off > "$t/conf/remote-session/workspace"
run "$src/bin/remote-session" capabilities
[ "$rc" = 0 ] && [ "$out" = "$old" ] && ok "a file with another value changes nothing" || bad "file other: exit $rc: $out"

rs_summary
