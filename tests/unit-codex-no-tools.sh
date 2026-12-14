#!/usr/bin/env bash
# Contract and process checks only: no terminal, host connection or model.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
. "$root/lib/host-2-codex.sh"
rs_tmpdir
fixture=$root/tests/fixtures-codex/tools
CODEX_TOOL_SERVERS=$(cat "$fixture/mcp.json")
codex_processes() { echo 111; }
ps() { [ "$process" != unreadable ] || return 1; printf '%s\n' "$process"; }
for process in '/usr/bin/node /opt/tools/node_repl.js' '/opt/tools/cua_repl' '/opt/tools/codex_app' '/usr/bin/demo-mcp' '/bin/bash /usr/bin/demo-mcp' unreadable; do
  out=$(codex_tools_process_check 2>&1); rc=$?
  [ "$rc" = 1 ] && [ -n "$out" ] && ok "tool or unreadable process refused: $process" || bad "process passed: $process: $out"
done
CODEX_TOOL_SERVERS='[{"name":"shell-server","transport":{"type":"stdio","command":"bash","args":["-lc","node /opt/tools/server.js"]}}]'
process='/bin/bash -lc node /opt/tools/server.js'
out=$(codex_tools_process_check 2>&1); rc=$?
[ "$rc" = 1 ] && grep -q shell-server <<<"$out" && ok 'configured shell command is recognized in ps output' || bad "shell server passed: $rc: $out"
process='/usr/bin/codex -C /tmp/project-no-mcp -c mcp_servers.alpha.enabled=false'
out=$(codex_tools_process_check 2>&1); rc=$?
[ "$rc" = 0 ] && ok 'Codex argv is not mistaken for an MCP process' || bad "Codex process: $out"
# A plugin's server leaves the listing once plugins are off; the process check must still know its command.
prepared=$(
  fail() { echo "FAIL: $*"; exit 5; }
  codex_tools_cli() {
    case " $* " in *' --help '*) echo '--disable <FEATURE>'; return ;; *' features '*) cat "$fixture/features.txt"; return ;; esac
    case " ${CODEX_ARGS[*]} " in *' plugins '*) echo '[]' ;; *) echo '[{"name":"plug","enabled":true,"transport":{"type":"stdio","command":"node","args":["/plugin/server.js"]}}]' ;; esac
  }
  CODEX_ARGS=(--no-daemon); codex_tools_prepare
  process='/usr/bin/node /plugin/server.js'; codex_tools_process_check
); rc=$?
[ "$rc" = 1 ] && grep -qF plug <<<"$prepared" && ok "a plugin server's process is still recognized" || bad "plugin server process passed: $rc: $prepared"
out=$(codex_tools_feature_check < "$fixture/features.txt" 2>&1); rc=$?
[ "$rc" = 0 ] && ok 'captured feature listing supports apps and plugins' || bad "feature contract: $rc: $out"
for missing in apps plugins; do
  out=$(awk -v missing="$missing" '$1 != missing' "$fixture/features.txt" | codex_tools_feature_check 2>&1); rc=$?
  [ "$rc" = 1 ] && grep -qF "$missing" <<<"$out" && ok "missing $missing feature refuses startup" || bad "missing $missing: $rc: $out"
done
# This is captured current CLI help, not a hand-written list of flags.
grep -q -- '--disable <FEATURE>' "$fixture/help.txt" && grep -q -- '--config <key=value>' "$fixture/help.txt" \
  && ok 'current CLI advertises feature and config overrides' || bad 'captured CLI flag contract changed'
rs_summary
