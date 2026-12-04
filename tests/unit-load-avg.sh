#!/usr/bin/env bash
# unit-load-avg.sh: uptime_load, the 1-minute load figure start's failure line names on a host with no /proc/loadavg (a Mac), read
# from uptime's text as a Mac and Linux print it, a decimal comma included; and load_avg prints a number or "unknown", never
# uptime's text. Runs the real functions here, in a fresh bash, with no tmux and no Claude session.
# Usage: tests/unit-load-avg.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib/host-body.sh"
body=$(rs_host_text "$ROOT")
fns=$(sed -n '/^uptime_load() {/p' <<<"$body"; sed -n '/^load_avg() {/,/^}/p' <<<"$body")
grep -q '^uptime_load()' <<<"$fns" && grep -q '^load_avg()' <<<"$fns" && ok "uptime_load and load_avg are in the host body" || bad "missing: $fns"
ul() { printf '%s\n' "$1" | bash -c "$fns"$'\nuptime_load'; }

echo "== uptime's text, as each host prints it"
check() { got=$(ul "$2"); [ "$got" = "$3" ] && ok "$1: $3" || bad "$1: got '$got', want '$3'"; }
check "a Mac"                "17:21  up 3 days,  4:02, 5 users, load averages: 11.02 9.8 8.1" 11.02
check "Linux"                " 17:21:05 up 3 days,  4:02,  2 users,  load average: 0.10, 0.20, 0.30" 0.10
check "a Mac, decimal comma" "17:21  up 3 days, 5 users, load averages: 1,23 1,45 1,67" 1,23
check "Linux, decimal comma" " 17:21:05 up 4:02,  2 users,  load average: 0,10, 0,20, 0,30" 0,10

echo "== load_avg prints a number or unknown"
got=$(bash -c "$fns"$'\nload_avg')
[[ $got =~ ^[0-9]+([.,][0-9]+)?$ || $got = unknown ]] && ok "here: '$got'" || bad "here: '$got'"
got=$(PATH=/nonexistent "$BASH" -c "$fns"$'\n[ -r /proc/loadavg ] && echo skip || load_avg' 2>/dev/null)
[ "$got" = skip ] || [ "$got" = unknown ] && ok "no uptime and no /proc/loadavg: unknown (or this host has /proc)" || bad "with no uptime: '$got'"

rs_summary
