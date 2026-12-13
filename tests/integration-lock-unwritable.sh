#!/usr/bin/env bash
# Existing non-writable typing folders fail before typing, including reload's per-session reporting; bash 3.2 compatible.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
[ "$(id -u)" != 0 ] || { echo 'SKIP permission cases: root can write despite directory mode bits'; exit 2; }
command -v tmux >/dev/null 2>&1 || { echo 'needs tmux'; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
unset TMUX
rs_tmpdir tmux
export HOME=$t/home XDG_CONFIG_HOME=$t/config REMOTE_SESSION_HOST=local
STATE=$HOME/.local/state/remote-session
mkdir -p "$STATE/typing" "$HOME"
trap 'chmod u+w "$STATE/typing"; rs_tmux_end; rm -rf "$t"' EXIT
rs_claude_copy sleep "$t/peer/claude"
for name in first second; do
  tmux -u new-session -d -s "rs-$name" -x 100 -y 30 "printf 'ready $name\\n'; exec $(printf %q "$t/peer/claude") 600"
  rs_wait_pane "=rs-$name:" "ready $name" || exit 1
  printf '%s Stop\n' "$(date +%s)" > "$STATE/$name.events"
done
lockdir() { local k; k=$(tmux -u display-message -p -t "=rs-$1:" '#{socket_path}')/rs-$1; k=${k//[^A-Za-z0-9._-]/_}; [ ${#k} -le 200 ] || k=${k: -200}; printf '%s/typing/%s' "$STATE" "$k"; }
# Each command owns a process group so the red-on-base timeout also ends its host-side shell.
run_fast() {
  python3 - "$t" "$root/bin/remote-session" "$@" <<'PY'
import os, signal, subprocess, sys, time
from pathlib import Path
folder = Path(sys.argv[1])
start = time.monotonic()
p = subprocess.Popen(sys.argv[2:], stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
try:
    out, err = p.communicate(timeout=float(os.environ.get('LOCK_COMMAND_TIMEOUT', '5')))
    code = p.returncode
except subprocess.TimeoutExpired:
    os.killpg(p.pid, signal.SIGKILL)
    out, err = p.communicate()
    code = 124
(folder / 'stdout').write_bytes(out)
(folder / 'stderr').write_bytes(err)
(folder / 'result').write_text(f'{code} {time.monotonic() - start:.6f}\n')
PY
  read -r rc elapsed < "$t/result"
  out=$(cat "$t/stdout"); err=$(cat "$t/stderr")
}
for held in absent present; do
  chmod u+w "$STATE/typing"
  for name in first second; do
    rm -rf "$(lockdir "$name")"
    if [ "$held" = present ]; then mkdir "$(lockdir "$name")"; printf '%s\n' 'send other-owner' > "$(lockdir "$name")/owner"; fi
    tmux -u capture-pane -p -t "=rs-$name:" > "$t/$name.before"
  done
  chmod 500 "$STATE/typing"
  reason=$(LC_ALL=C mkdir "$STATE/typing/check-reason" 2>&1)
  [ ! -d "$STATE/typing/check-reason" ] || { bad 'filesystem did not enforce the unwritable directory'; exit 1; }
  export LC_ALL=C
  run_fast send first never-type-this
  [ "$rc" = 5 ] && awk -v s="$elapsed" 'BEGIN {exit !(s < 2)}' && ok "send with $held lock: exit 5 in under 2 seconds" || bad "send with $held lock: exit $rc after ${elapsed}s"
  [[ $err == *"can't write to $STATE/typing:"* && $err == *'Permission denied'* && $err == *'run this outside the sandbox, or let it write there'* ]] && ok "send with $held lock: folder, system reason and remedy" || bad "send with $held lock: missing diagnostic: $err (filesystem said $reason)"
  [ -z "$out" ] && ok "send with $held lock: no success output" || bad "send with $held lock: stdout [$out]"
  run_fast reload --all
  [ "$rc" = 5 ] && ok "reload --all with $held locks: exit 5" || bad "reload --all with $held locks: exit $rc after ${elapsed}s"
  for name in first second; do
    line=$(grep "^$name:" <<< "$out")
    [[ $line == *"can't write to $STATE/typing:"* && $line == *'Permission denied'* && $line == *'run this outside the sandbox, or let it write there'* ]] && ok "reload --all with $held locks: $name has its own reason" || bad "reload --all with $held locks: no reason for $name: [$out] stderr [$err]"
    tmux -u capture-pane -p -t "=rs-$name:" > "$t/$name.after"
    cmp -s "$t/$name.before" "$t/$name.after" && ok "$held lock: nothing typed into $name" || bad "$held lock: typed into $name"
  done
done

echo '== a held lock in a writable folder keeps the normal wait and exit 1'
chmod u+w "$STATE/typing"
for name in first second; do rm -rf "$(lockdir "$name")"; done
mkdir "$(lockdir first)"; printf '%s\n' 'send other-owner' > "$(lockdir first)/owner"
for command in send reload; do
  tmux -u capture-pane -p -t '=rs-first:' > "$t/held.before"
  if [ "$command" = send ]; then LOCK_COMMAND_TIMEOUT=35 run_fast send first never-type-this
  else LOCK_COMMAND_TIMEOUT=35 run_fast reload first; fi
  [ "$rc" = 1 ] && awk -v s="$elapsed" 'BEGIN {exit !(s >= 29 && s < 35)}' && ok "$command: writable held lock waits and exits 1" || bad "$command: writable held lock exit $rc after ${elapsed}s"
  [[ $out$err == *'skipped (another remote-session is typing into it)'* ]] && ok "$command: held-lock message retained" || bad "$command: wrong held-lock message: $out $err"
  tmux -u capture-pane -p -t '=rs-first:' > "$t/held.after"
  cmp -s "$t/held.before" "$t/held.after" && ok "$command: held lock prevents typing" || bad "$command: typed while another caller held the lock"
done
rs_summary
