#!/usr/bin/env bash
# Caller-visible Codex refusals happen before contacting a host. Starts no ssh, tmux or model.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
export HOME=$t/home XDG_CONFIG_HOME=$t/config REMOTE_SESSION_HOST=unreachable.invalid
mkdir -p "$HOME" "$XDG_CONFIG_HOME"
refused() { local flag=$1; shift; local out rc; out=$("$root/bin/remote-session" start demo demo "$@" 2>&1); rc=$?
  [ "$rc" = 64 ] && grep -qF -- "$flag" <<<"$out" && ! grep -qi 'ssh\|usage:' <<<"$out" \
    && ok "$flag refused before ssh" || bad "$flag: exit $rc: $out"; }
out=$("$root/bin/remote-session" capabilities)
grep -qx cli-codex <<<"$out" && ok cli-codex || bad 'cli-codex capability missing'
grep -qx codex-no-tools <<<"$out" && ok codex-no-tools || bad 'codex-no-tools capability missing'
grep -qx codex-preflight <<<"$out" && ok codex-preflight || bad 'codex-preflight capability missing'
refused --no-tools --mode auto --no-tools
refused --no-tools --mode auto --cli claude --no-tools
for mode in manual acceptEdits dontAsk bypassPermissions wrong; do refused --mode --cli codex --mode "$mode"; done
for effort in HIGH 'low;exit' '' 'low high'; do refused --effort --mode auto --effort "$effort" --cli codex; done
for cli in unknown ''; do refused --cli --cli "$cli" --mode auto; done
for option in --advisor --agent --allow --settings --plugin-dir --title --session-name --secret --resume; do
  case $option in --settings) value='{}' ;; --plugin-dir) value=/tmp/demo ;; --resume) value=11111111-1111-1111-1111-111111111111 ;; *) value=demo ;; esac
  refused "$option" --mode auto "$option" "$value" --cli codex
done
for option in --with-plugin --remote-control; do refused "$option" "$option" --mode auto --cli codex; done
refused --effort --mode auto --cli claude --effort low
refused --add-dir --mode auto --add-dir /tmp/demo
refused --network --mode auto --network
refused --add-dir --cli codex --mode plan --add-dir /tmp/demo
refused --network --cli codex --mode plan --network
refused --add-dir --cli codex --mode auto --add-dir relative
dirs=(); for _ in 1 2 3 4 5 6 7 8 9; do dirs+=(--add-dir /tmp/demo); done
refused --add-dir --cli codex --mode auto "${dirs[@]}"
for prompt in '/help' '!date' $'hi\033bye' $'hi\rbye'; do refused prompt --cli codex --mode auto "$prompt"; done
# A cloud name is validated before Codex's stale-record cleanup may build a path from it.
mkdir -p "$HOME/.local/state/remote-session"
printf 'keep\n' > "$HOME/.local/state/sentinel.startfail"
out=$(REMOTE_SESSION_HOST=local "$root/bin/remote-session" cloud ../sentinel demo --model demo prompt 2>&1); rc=$?
[ "$rc" = 5 ] && [ -e "$HOME/.local/state/sentinel.startfail" ] && ok 'invalid cloud name cannot remove an outside record' || bad "cloud name boundary: $rc: $out"
rs_summary
