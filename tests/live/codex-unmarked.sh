#!/usr/bin/env bash
# Real Codex process dispatch over a local or SSH host; no model prompt is sent.
set -uo pipefail
[ "$(uname -s)" = Linux ] && [ "${CAT_HERDER_LIVE:-}" = 1 ] || { echo 'Run through a tracked remote Linux slot'; exit 2; }
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tests/lib/common.sh"
. "$root/lib/host-2-codex.sh"
rs_tmpdir
rs=$root/bin/remote-session
unset TMUX TMUX_PANE TMUX_TMPDIR
export REMOTE_SESSION_HOST=${RS_LIVE_HOST:-local} REMOTE_SESSION_START_WAIT=60
if [ "$REMOTE_SESSION_HOST" = local ]; then on_host() { bash -c "$1"; }; else on_host() { ssh -o BatchMode=yes "$REMOTE_SESSION_HOST" "$1"; }; fi
work=$(on_host 'mkdir -p "$HOME/runs" && mktemp -d "$HOME/runs/rs-codex-unmarked.XXXXXX"') || exit 1
[ -n "$work" ] || exit 1
suffix=$(printf %s "${work##*.}" | tr A-Z a-z)
export REMOTE_SESSION_TMUX_SOCKET=codex-wake-$$-$suffix
raw=wake-$$-$suffix-unmarked marked=wake-$$-$suffix-marked
evidence=${RS_CODEX_WAKE_EVIDENCE:-$(mktemp -d /tmp/rs-codex-unmarked.XXXXXX)}
mkdir -p "$evidence"
printf -v work_q %q "$work"
tm() { local line; printf -v line '%q ' tmux -u -L "$REMOTE_SESSION_TMUX_SOCKET" "$@"; on_host "$line"; }
cleanup() {
  local name
  for name in "$raw" "$marked"; do
    if tm has-session -t "=rs-$name" 2>/dev/null; then
      # Mark only this script's fresh sessions after the checks, so the product's stop accepts them.
      tm set-option -t "=rs-$name:" @rs_cli codex
      "$rs" stop "$name" > "$evidence/$name-stop.log" 2>&1
    fi
  done
  on_host "rm -rf -- $work_q"
  rm -rf "$t"
}
trap cleanup EXIT
die() { bad "$*"; echo "evidence: $evidence"; echo "$pass passed, $fail failed"; exit 1; }
call() { rc=0; out=$("$rs" "$@" 2>&1) || rc=$?; }
trust=$(python3 - "$work" <<'PY'
import json,sys
print('projects={'+json.dumps(sys.argv[1])+'={trust_level="trusted"}}')
PY
)
printf -v launch '%q ' codex --no-daemon -C "$work" -s read-only -a on-request -m gpt-6-luna -c 'model_reasoning_effort="low"' -c check_for_update_on_startup=false -c "$trust"
tm new-session -d -s "rs-$raw" -x 200 -y 50 "$launch; sleep 300" || die 'unmarked start failed'
previous='' ready=''
for i in $(seq 1 60); do
  call screen "$raw"
  [ "$rc" = 0 ] || die "screen: $rc/$out"
  if [ "$(codex_screen <<<"$out")" = ready ] && [ "$out" = "$previous" ]; then ready=1; break; fi
  previous=$out
  sleep 1 # poll: at most sixty seconds for a stable empty real Codex screen.
done
[ -n "$ready" ] || die 'unmarked screen never became ready'
printf '%s\n' "$out" > "$evidence/before.screen"
on_host 'codex --version' > "$evidence/version.txt"
[ -z "$(tm display-message -p -t "=rs-$raw:" '#{@rs_cli}')" ] || die 'fixture unexpectedly marked'
ok 'fresh real Codex is unmarked under its shell'
notice="remote-session: $raw runs Codex but was not started by remote-session start --cli codex; restart it that way to use idle or send with it"
call idle "$raw" --why
[ "$rc" = 5 ] && [ "$out" = "$notice" ] || die "idle: $rc/$out"
ok 'idle refuses with the named restart'
call send "$raw" 'this must not be submitted'
[ "$rc" = 5 ] && [ "$out" = "$notice" ] || die "send: $rc/$out"
ok 'send refuses with the named restart'
call screen "$raw"
printf '%s\n' "$out" > "$evidence/after.screen"
[ "$rc" = 0 ] && cmp -s "$evidence/before.screen" "$evidence/after.screen" || die 'the unmarked screen changed'
[ -z "$(tm display-message -p -t "=rs-$raw:" '#{@rs_cli}')" ] || die 'a read or refusal adopted the session'
ok 'screen is unchanged and the session remains unmarked'
call list
row=$(awk -v name="$raw" '$1 == name { print }' <<<"$out")
[ "$rc" = 0 ] && { [ "$row" = "$raw codex?" ] || [ "$row" = "$raw codex? ($REMOTE_SESSION_TMUX_SOCKET socket)" ]; } || die "list: $rc/$out"
ok 'list reports codex? without exited'
call start "$marked" "$work" --cli codex --mode plan --model gpt-6-luna --effort low
[ "$rc" = 0 ] || die "marked start: $rc/$out"
call idle "$marked"
[ "$rc" = 0 ] && [ "$out" = idle ] || die "marked idle: $rc/$out"
ok 'a launcher-started Codex reads idle'
echo "evidence: $evidence"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
