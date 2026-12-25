#!/usr/bin/env bash
# Live check of `remote-session usage` against Claude Code's own /usage: one throwaway session, one prompt, one run.
# The mod records a reading only after a model response, so this sends one short prompt on Haiku 5.5 (claude-haiku-5-5), a cent or two.
# Order: (1) read the host's 5-hour figure and refuse at 80% or more; (2) start one session, record the tip and the session's name;
# (3) send one prompt, once, wait for the turn to end (time cap), record the times; (4) open /usage and save its screen, then run
# `usage` and `usage --json` and save both, each with its time; (5) pass when the reading names this session, read_at is not older
# than the prompt's send time, and both figures are within a point of /usage. No rerun: a difference is reported, not retried.
# The times are the host's clock (the one read_at is written in): sent, turn end, read_at; all three are printed.
# (6) the end, on failure too: stop the session by its exact name, end the tmux server this run made, and remove only the files and
# the folder it made. Exit 0 pass, 1 fail, 2 not started (bad setup, or the 5-hour figure at 80% or more or unreadable: nothing was spent, so it may start again),
# 3 not comparable (last-known figures or a rate-limit note on /usage), 4 layout not recognised (a figure on /usage could not be read).
# Usage: RS_USAGE_LIVE_HOST=<host>|local RS_USAGE_LIVE_5H_CMD='<command>' tests/live/usage.sh [--dry]
#   RS_USAGE_LIVE_5H_CMD: a command run on the host that prints a line `claude 5-hour <N>% ...` (the host's own plan-usage reader); it is
#   required, since the plugin names no tool of its own for this. A command that prints no such line, or no number, is a refusal (exit 2).
#   --dry     prints the plan and what it would run, starts nothing, sends nothing
# Evidence goes to $RS_USAGE_LIVE_OUT (default ./usage-live-<stamp>): tip, name, times, usage-screen.txt, usage.txt, usage.json, result.
# Live: never on the Mac's own sessions; the host is named on purpose (no default), and the sessions run on a tmux server of their own.
set -uo pipefail
RS=$(cd "$(dirname "$0")/../.." && pwd)/bin/remote-session
HOST=${RS_USAGE_LIVE_HOST:-}
MODEL=claude-haiku-5-5
CAP_TURN=180    # seconds the turn may take
LIMIT_5H=80     # a 5-hour figure at or above this: do not start
PROMPT='Reply with the single word PONG.'
DRY=0; [ "${1:-}" != --dry ] || DRY=1
CMD5=${RS_USAGE_LIVE_5H_CMD:-}
[ -n "$CMD5" ] || { echo "set RS_USAGE_LIVE_5H_CMD to the command that prints the host's 5-hour figure"; exit 2; }
[ -n "$HOST" ] || { echo "set RS_USAGE_LIVE_HOST to the host (<host>, or local to run on it)"; exit 2; }
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
N=rs-usage-live-$$
OUT=${RS_USAGE_LIVE_OUT:-$PWD/usage-live-$STAMP}
if [ "$HOST" = local ]; then on_host() { bash -c "$1"; }; else on_host() { ssh -o BatchMode=yes "$HOST" "$1"; }; fi
export REMOTE_SESSION_HOST=$HOST
export REMOTE_SESSION_MODEL=$MODEL
export REMOTE_SESSION_TMUX_SOCKET=$N          # a server of its own: nothing else on the host is touched
# shellcheck disable=SC2016  # the host's own $HOME
HH=$(on_host 'echo $HOME' 2>/dev/null)
case $HH in /?*) ;; *) echo "cannot read the host's home folder (got '$HH')"; exit 2 ;; esac
D=$HH/runs/$N                                  # an absolute folder: start takes only a path starting with / as absolute
say() { echo "$*" | tee -a "$OUT/result"; }
hnow() { on_host 'date +%s'; }                # the host's clock in epoch seconds

TIP=$(git -C "$(dirname "$RS")/.." rev-parse --verify 'HEAD^{commit}')
DIRTY=$(git -C "$(dirname "$RS")/.." status --porcelain | head -1)
echo "plan: host=$HOST model=$MODEL session=$N dir=$D tip=$TIP prompt='$PROMPT' turn cap=${CAP_TURN}s out=$OUT"
if [ "$DRY" = 1 ]; then
  echo "dry: would read the host's 5-hour figure ($CMD5; refuse at ${LIMIT_5H}% or more), mkdir $D,"
  echo "dry: start $N $D --mode default --model $MODEL, send the prompt once, wait for idle and a reply,"
  echo "dry: send /usage, save the screen, then usage and usage --json, compare, then stop $N and remove only what it made"
  exit 0
fi
[ -z "$DIRTY" ] || { echo "the checkout has changes: this must run on a committed tip"; exit 2; }
mkdir -p "$OUT" || exit 2
say "tip $TIP"; say "session $N"; say "claude on $HOST: $(on_host 'claude --version' 2>&1 | head -1)"

# (1) the host's 5-hour figure, just before
P5=$(on_host "$CMD5" 2>/dev/null | awk '$1 == "claude" && $2 == "5-hour" { sub(/%.*/, "", $3); print $3; exit }')
say "5-hour figure before: ${P5:-unreadable} at $(date -u +%H:%M:%SZ)"
[[ ${P5:-} =~ ^[0-9]+$ ]] || { say "cannot read the host's 5-hour figure: not starting"; exit 2; }
[ "$P5" -lt "$LIMIT_5H" ] || { say "5-hour figure ${P5}% is at or over ${LIMIT_5H}%: not starting; tell the planner"; exit 2; }

MADE_DIR=0 STARTED=0
# shellcheck disable=SC2329  # run by the EXIT trap
cleanup() {  # (6) only what this run made, by exact name
  [ "$STARTED" = 0 ] || "$RS" stop "$N" >/dev/null 2>&1
  on_host "tmux -L $N kill-server 2>/dev/null; rm -f \"\${TMUX_TMPDIR:-/tmp}/tmux-\$(id -u)/$N\";
    rm -f ~/.local/state/remote-session/$N.*;
    [ $MADE_DIR = 0 ] || rmdir \"$D\" || echo \"could not remove $D\";
    ls ~/.local/state/remote-session 2>/dev/null | grep -F -- '$N' | sed 's/^/left behind: /'" 2>&1 | tee -a "$OUT/result"
  say "left as they are: the trust entry for $D in ~/.claude.json, and the transcript under ~/.claude/projects"
}
trap cleanup EXIT
fail() { say "FAIL: $*"; "$RS" screen "$N" --lines 40 2>&1 | sed 's/^/    screen | /' | tee -a "$OUT/result"; RC=1; }
RC=0

# (2) one session
if on_host "test -d \"$HH/runs\" && mkdir \"$D\""; then MADE_DIR=1; else say "cannot make $D (is $HH/runs there?)"; exit 2; fi
"$RS" start "$N" "$D" --mode default --model "$MODEL" >"$OUT/start.txt" 2>&1 || { STARTED=1; say "start failed:"; cat "$OUT/start.txt"; exit 1; }
STARTED=1

# (3) one prompt, once
SENT=$(hnow); say "prompt sent at host time $SENT ($(date -u +%H:%M:%SZ) here)"
"$RS" send "$N" "$PROMPT" >"$OUT/send.txt" 2>&1 || { say "send failed:"; cat "$OUT/send.txt"; fail "send"; exit 1; }
END=""; i=0
while [ "$i" -lt "$CAP_TURN" ]; do
  sleep 2; i=$((i + 2))
  if [ "$("$RS" idle "$N" 2>/dev/null)" = idle ] && "$RS" reply "$N" >"$OUT/reply.txt" 2>/dev/null; then END=$(hnow); break; fi
done
[ -n "$END" ] || { fail "the turn did not end within ${CAP_TURN}s"; exit 1; }
say "turn ended at host time $END ($((END - SENT))s after the prompt); reply: $(head -c 80 "$OUT/reply.txt")"
sleep 3   # the hook writes after the response; one beat before anything reads

# (4) /usage, then usage and usage --json, each saved with its time. /usage fetches the limits, so the bars may come late: poll the
# screen about once a second, up to 30 s, until both figures read; the last screen and its time are saved either way
scr_figs() {  # the 5-hour and weekly percent on the saved screen, "-" for one that cannot be read
  LC_ALL=C awk '/Current session/ { k = "5h" } /Current week \(all models\)/ { k = "7d" }
    match($0, /[0-9]+(\.[0-9]+)?% used/) && k != "" && !(k in v) { v[k] = substr($0, RSTART, RLENGTH - 6) }
    END { printf "%s %s\n", ("5h" in v ? v["5h"] : "-"), ("7d" in v ? v["7d"] : "-") }' "$OUT/usage-screen.txt"; }
"$RS" send "$N" /usage >"$OUT/send-usage.txt" 2>&1; RCU=$?
[ "$RCU" = 0 ] || fail "send /usage exited $RCU: $(head -c 200 "$OUT/send-usage.txt")"
i=0; S5=- S7=-
while [ "$i" -lt 30 ]; do
  sleep 1; i=$((i + 1))
  UT=$(hnow); "$RS" screen "$N" --lines 60 >"$OUT/usage-screen.txt" 2>&1
  read -r S5 S7 <<<"$(scr_figs)"
  [ "$S5" = - ] || [ "$S7" = - ] || break
done
say "/usage screen saved at host time $UT after ${i}s"
T1=$(hnow); "$RS" usage >"$OUT/usage.txt" 2>&1; RC1=$?
T2=$(hnow); "$RS" usage --json >"$OUT/usage.json" 2>&1; RC2=$?
say "usage at host time $T1 exit $RC1; usage --json at host time $T2 exit $RC2"
cat "$OUT/usage.txt" | tee -a "$OUT/result"; cat "$OUT/usage.json" | tee -a "$OUT/result"

# (5) the three checks
[ "$RC1" = 0 ] && [ "$RC2" = 0 ] || fail "usage exited $RC1 and --json $RC2"
GOT=$(python3 -I - "$OUT/usage.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d["session"], d["read_at"], d["five_hour"]["percent"], d["seven_day"]["percent"])
PY
) || GOT=""
read -r G_SESSION G_AT G5 G7 <<<"$GOT"
say "times (host clock): prompt sent $SENT, turn ended $END, read_at ${G_AT:-?}"
say "reading names session: ${G_SESSION:-?} (this run: $N)"
say "figures: usage 5h=${G5:-?} 7d=${G7:-?}; /usage 5h=${S5:-?} 7d=${S7:-?}"
[ "${G_SESSION:-}" = "$N" ] || fail "the reading names ${G_SESSION:-nothing}, not this session"
[[ ${G_AT:-} =~ ^[0-9]+$ ]] && [ "$G_AT" -ge "$SENT" ] || fail "read_at ${G_AT:-?} is older than the prompt's send time $SENT"
STALE=0; grep -qiE 'last-known|rate.?limit' "$OUT/usage-screen.txt" && STALE=1
near() { [[ ${1:-} =~ ^[0-9.]+$ && ${2:-} =~ ^[0-9.]+$ ]] && awk -v a="$1" -v b="$2" 'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= 1) }'; }
if [ "$STALE" = 1 ]; then
  say "NOT COMPARABLE: the /usage screen shows last-known figures or a rate-limit note (saved in $OUT/usage-screen.txt); tell the planner. No key pressed, no rerun."
  [ "$RC" != 0 ] || RC=3
elif [ "$S5" = - ] || [ "$S7" = - ]; then
  say "LAYOUT NOT RECOGNISED: a figure on the /usage screen could not be read (5h=$S5 7d=$S7); the reviewer compares $OUT/usage-screen.txt with $OUT/usage.json by eye"
  [ "$RC" != 0 ] || RC=4
else
  near "${G5:-}" "$S5" || fail "the 5-hour figures differ by more than a point: usage ${G5:-?}, /usage $S5; another session may have moved them between the reads (usage at $T1, screen at $UT): note both times and ask the planner"
  near "${G7:-}" "$S7" || fail "the weekly figures differ by more than a point: usage ${G7:-?}, /usage $S7 (usage at $T1, screen at $UT): note both times and ask the planner"
fi
[ "$RC" != 0 ] || say "PASS"
exit "$RC"
