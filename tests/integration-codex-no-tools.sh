#!/usr/bin/env bash
# Offline startup peer: tools are disabled before any prompt, and a bad check ends only the created session.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
codex_setup
mv "$t/bin/codex" "$t/bin/codex-tui"
printf '#!/usr/bin/env bash\nexec python3 %q %q "$@"\n' "$root/tests/lib/fake-codex-tools.py" "$t" > "$t/bin/codex"
chmod +x "$t/bin/codex"
# Captured bootstrap error: quoted and unknown segments add a server with no transport.
bootstrap=$(cat "$root/tests/fixtures-codex/tools/invalid-transport.txt")
probe=$("$t/bin/codex" -c 'mcp_servers."alpha".enabled=false' mcp list --json 2>&1); probe_rc=$?
[ "$probe_rc" = 1 ] && [ "$probe" = "$bootstrap" ] && ok 'quoted override matches the real bootstrap-error contract' || bad "quoted override peer: $probe_rc: $probe"
probe=$("$t/bin/codex" -c mcp_servers.no_such_srv.enabled=false mcp list --json 2>&1); probe_rc=$?
[ "$probe_rc" = 1 ] && grep -qF 'in `mcp_servers.no_such_srv`' <<<"$probe" && ok 'unknown override segment refuses like the real CLI' || bad "unknown override peer: $probe_rc: $probe"
rs start isolated demo --cli codex --mode auto --no-tools
[ "$rc" = 0 ] && ok 'tools-off start succeeds' || bad "tools-off start: $rc: $out"
if [ -f "$t/log/isolated/argv" ]; then
  python3 - "$t/log/isolated/argv" "$t/tool-calls.jsonl" <<'PY'
import json, sys
args = json.load(open(sys.argv[1]))
configs = [args[i+1] for i, value in enumerate(args[:-1]) if value == '-c']
for value in ['mcp_servers.alpha.enabled=false', 'mcp_servers.beta-two.enabled=false', 'check_for_update_on_startup=false']:
    assert value in configs, (value, configs)
assert not any(value.startswith('mcp_servers.codex_app.') for value in configs), configs
assert not any(value.startswith('plugins.') for value in configs), configs
features = [args[i+1] for i, value in enumerate(args[:-1]) if value == '--disable']
assert features == ['apps', 'plugins', 'browser_use', 'browser_use_external', 'computer_use', 'in_app_browser'], features
calls = [json.loads(line) for line in open(sys.argv[2])]
for command in ('mcp',):
    checks = [call for call in calls if command in call and 'list' in call]
    assert len(checks) >= 2, checks
    for value in configs:
        assert value in checks[-1], (value, checks[-1])
PY
  [ "$?" = 0 ] && ok 'dynamic servers and features are off in launch and check' || bad 'off argv/check'
else bad 'no-tools never reached fake Codex'; fi
stopped isolated
echo plugin-server > "$t/tools-how"
rs start plugged demo --cli codex --mode auto --no-tools
[ "$rc" = 0 ] && ok "a plugin's server is turned off with its plugin, with no override" || bad "plugin server: $rc: $out"
stopped plugged
echo all-off > "$t/tools-how"
rs start alloff demo --cli codex --mode auto --no-tools
[ "$rc" = 0 ] && ok 'no enabled server: the start succeeds with no override' || bad "all off: $rc: $out"
stopped alloff
echo builtin-on > "$t/tools-how"
rs start builtin demo --cli codex --mode auto --no-tools 'must never be typed'
[ "$rc" = 5 ] && grep -qxF -- 'remote-session: --no-tools: Codex cannot turn off MCP server: codex_app' <<<"$out" \
  && ! tmux has-session -t =rs-builtin 2>/dev/null && [ ! -e "$t/log/builtin/argv" ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] \
  && ok 'an enabled built-in server refuses before launch, by name' || bad "enabled built-in: $rc: $out"
for failure in server malformed missing-apps missing-plugins; do
  echo "$failure" > "$t/tools-how"
  rs start rejected demo --cli codex --mode auto --no-tools 'must never be typed'
  case $failure in
    server) detail='remote-session: --no-tools: MCP servers still enabled: alpha, beta-two' ;;
    malformed) detail='remote-session: --no-tools: MCP server list could not be read after start' ;;
    missing-apps) detail='remote-session: --no-tools: Codex feature missing: apps' ;;
    missing-plugins) detail='remote-session: --no-tools: Codex feature missing: plugins' ;;
  esac
  [ "$rc" = 5 ] && grep -qxF -- "$detail" <<<"$out" && ! tmux has-session -t =rs-rejected 2>/dev/null \
    && [ ! -f "$t/log/rejected/paste" ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] \
    && ok "$failure check fails closed before prompt and cleans up" || bad "$failure check: $rc: $out"
done
number=0
for name in 'with.dot' 'with space' 'with"quote' 'with/slash' ''; do
  number=$((number + 1)); session=badname-$number
  printf 'name:%s\n' "$name" > "$t/tools-how"
  rs start "$session" demo --cli codex --mode auto --no-tools 'must never be typed'
  detail=$(python3 -c 'import json, sys; print("remote-session: --no-tools: MCP server name cannot be used in a bare override: " + json.dumps(sys.argv[1], ensure_ascii=True))' "$name")
  [ "$rc" = 5 ] && grep -qxF -- "$detail" <<<"$out" && ! tmux has-session -t "=rs-$session" 2>/dev/null \
    && [ ! -e "$t/log/$session/argv" ] && [ "${out##*$'\n'}" = 'remote-session: start-left: none' ] \
    && ok 'unrepresentable server name refuses before Codex launch' || bad "invalid name $number: $rc: $out"
done
rs_summary
