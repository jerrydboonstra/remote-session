#!/usr/bin/env bash
# Paid Codex-only check. Run through a remote test slot with CAT_HERDER_LIVE=1; never starts or calls Claude.
set -uo pipefail
[ "${CAT_HERDER_LIVE:-}" = 1 ] || { echo 'Run this Codex live check through a remote test slot'; exit 2; }
. "$(dirname "$0")/../lib/common.sh"
. "$(dirname "$0")/../lib/codex.sh"
unset TMUX
root=$(cd "$(dirname "$0")/../.." && pwd)
rs_tmpdir tmux
rs=$root/bin/remote-session
export REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/runs REMOTE_SESSION_TMUX_SOCKET=codex-live
mkdir -p "$t/runs/a" "$t/runs/b"
names=(codex-live-a codex-live-b)
cleanup() {
  local n
  for n in "${names[@]}"; do
    if "$rs" stop "$n" >/dev/null 2>&1; then rm -f "$HOME/.local/state/remote-session/$n.events"; fi
  done
  rs_tmux_end codex-live
  rm -rf "$t"
}
trap cleanup EXIT
trust_digest() {
  python3 - <<'PY'
import hashlib, json, os, tomllib
p = os.path.expanduser('~/.codex/config.toml')
with open(p, 'rb') as f:
    projects = tomllib.load(f).get('projects', {})
trust = {k: v.get('trust_level') for k, v in projects.items() if isinstance(v, dict) and 'trust_level' in v}
print(hashlib.sha256(json.dumps(trust, sort_keys=True).encode()).hexdigest())
PY
}
before=$(trust_digest) || exit 1
echo 'codex live: two concurrent starts, isolated folders and explicit models'
start=$(date +%s)
prompt="Run the shell command sleep 35, then create $t/runs/a/finished containing done. Wait for the command to finish before replying done."
"$rs" start codex-live-a "$t/runs/a" --cli codex --mode auto --model gpt-6-luna --effort low "$prompt" > "$t/a.log" 2>&1 & a=$!
# No prompt on the second model: tests per-launch selection without making another model request.
"$rs" start codex-live-b "$t/runs/b" --cli codex --mode auto --model gpt-6.1-sol --effort low > "$t/b.log" 2>&1 & b=$!
ar=0 br=0; wait "$a" || ar=$?; wait "$b" || br=$?
cat "$t/a.log" "$t/b.log"
[ "$ar" = 0 ] && [ "$br" = 0 ] || { bad "concurrent starts: $ar/$br"; rs_summary; exit 1; }
[ ! -e "$t/runs/a/finished" ] && ok 'start returned before the long turn finished' || bad 'long turn finished before start returned'
"$rs" screen codex-live-a > "$t/a.screen"
"$rs" screen codex-live-b > "$t/b.screen"
grep -qi 'GPT-6-Luna' "$t/a.screen" && grep -qi 'GPT-6.1-Sol' "$t/b.screen" && ok 'each screen retains its own model' || bad 'model isolation'
busy=""
for _ in $(seq 1 120); do
  "$rs" screen codex-live-a > "$t/a.screen"
  grep -q 'esc to interrupt' "$t/a.screen" && busy=1
  [ ! -e "$t/runs/a/finished" ] || break
  sleep 1 # poll
done
[ -n "$busy" ] && [ -e "$t/runs/a/finished" ] && [ "$(( $(date +%s) - start ))" -ge 25 ] && ok 'long turn was busy and then finished after more than 25s' || bad 'long-turn evidence missing'
echo 'codex live: stop, then independent descendant process check'
for n in "${names[@]}"; do
  tmux -u -L codex-live list-panes -s -t "=rs-$n" -F '#{pane_pid}' > "$t/roots"
  LC_ALL=C TZ=UTC ps -A -o pid= -o ppid= -o lstart= -o comm= | python3 -c 'import sys
from pathlib import Path
rows={}
for line in sys.stdin:
 a=line.split(None,7)
 if len(a)==8: rows[int(a[0])]=(int(a[1]), " ".join(a[2:7]), a[7].strip())
seen={int(x) for x in Path(sys.argv[1]).read_text().split()}; old=set()
while seen != old:
 old=set(seen); seen.update(k for k,v in rows.items() if v[0] in seen)
for pid in sorted(seen):
 if pid in rows: print(str(pid)+"\t"+rows[pid][1]+"\t"+rows[pid][2])' "$t/roots" > "$t/pids"
  "$rs" stop "$n" || bad "$n stop failed"
  tmux -u -L codex-live has-session -t "=rs-$n" 2>/dev/null && bad "$n session remains after stop"
  while IFS=$'\t' read -r pid stamp command; do
    now=$(LC_ALL=C TZ=UTC ps -p "$pid" -o stat= -o lstart= 2>/dev/null | awk '$1 !~ /Z/ && NF >= 6 {print $2 " " $3 " " $4 " " $5 " " $6}') || continue
    [ "$now" != "$stamp" ] || bad "$n process $pid ($command) remains after stop"
  done < "$t/pids"
done
after=$(trust_digest) || exit 1
[ "$before" = "$after" ] && ok 'Codex trust entries unchanged' || bad 'Codex trust entries changed'
rs_summary
