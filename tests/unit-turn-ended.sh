#!/usr/bin/env bash
# Offline check of turn_ended, the screen read behind interrupt detection, against crafted screens.
# Runs the real function here, in a fresh bash, with no tmux and no Claude session. Its GNU and BSD date branches both
# run (BSD through a date function that answers as a Mac's does); to check a host's own awk and date, run it there.
# Usage: tests/unit-turn-ended.sh
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RS=$ROOT/bin/remote-session
. "$ROOT/tests/lib/host-body.sh"
fn=$(sed -n '/^turn_ended() {/,/^}/p' <<<"$(rs_host_text "$ROOT")")
run() { bash -s; }
run <<EOF
pass=0 fail=0
pane() { printf '%s\n' "\$SCREEN"; }
$fn
B=\$(printf '─%.0s' \$(seq 1 40))
# check <what> <line above the box> <last event HH:MM> <want 0 ended | 1 not> [status line]
check() {
  SCREEN=\$(printf '❯ hi\n%s\n\n%s\n❯ \n%s\n%s' "\$2" "\$B" "\$B" "\${5:-  ⏸ manual mode on · ← for agents}")
  turn_ended "\$(command date -d "today \$3" +%s 2>/dev/null || command date -j -f %H:%M "\$3" +%s)"; got=\$?
  if [ "\$got" = "\$4" ]; then pass=\$((pass + 1)); echo "  ok    \$1"
  else fail=\$((fail + 1)); echo "  FAIL  \$1: got \$got, want \$4"; fi
}
check "done line after the last event"  '✻ Brewed for 2s · done 10:15 PM' 22:14 0
check "done line in the same minute"    '✻ Brewed for 2s · done 10:15 PM' 22:15 0
check "a stale done line doesn't count" '✻ Brewed for 2s · done 10:15 PM' 22:16 1
check "a turn across midnight"          '✻ Brewed for 2s · done 12:01 AM' 23:59 0
check "an AM time before a PM event"    '✻ Brewed for 2s · done 9:00 AM'  13:00 1
check "the Interrupted line"            "  ⎿ "\$' '"Interrupted · What should Claude do instead?" 22:16 0
check "streamed prose is not an end"    '  some streamed prose' 22:16 1
check "esc to interrupt vetoes"         '✻ Brewed for 2s · done 10:15 PM' 22:14 1 '  ⏸ manual mode on · esc to interrupt'
check "an effort line above the box"    "\$(printf '✻ Brewed for 2s · done 10:15 PM\n\n◐ medium · /effort')" 22:14 0
check "an update notice below the done line" "\$(printf '✻ Brewed for 2s · done 10:15 PM\n\n✔ Update installed · Restart to apply')" 22:14 0
check "a usage banner above the box"    "\$(printf '✻ Brewed for 2s · done 10:15 PM\n\nYou have used 92%% of your weekly limit · resets Oct 22, 4pm · /usage-credits to keep using Claude Code')" 22:14 0
check "a notice does not rescue a stale done line" "\$(printf '✻ Brewed for 2s · done 10:15 PM\n\n◐ medium · /effort')" 22:16 1
check "a new prompt echo after a done line is a running turn" "\$(printf '✻ Brewed for 2s · done 10:15 PM\n❯ next\n◐ medium · /effort')" 22:14 1
check "a notice below tool output is not an end" "\$(printf '⏺ Reading\n◐ medium · /effort')" 22:14 1
check "exactly 4 notice lines are skipped"    "\$(printf '✻ Brewed for 2s · done 10:15 PM\na\nb\nc\nd')" 22:14 0
check "more than 4 notice lines are not skipped" "\$(printf '✻ Brewed for 2s · done 10:15 PM\na\nb\nc\nd\ne')" 22:14 1
# a BSD date (a Mac's): -d is refused and -r <epoch> is read, so turn_ended's second branch runs here too, wherever
# this test runs. Each -r call is recorded, to show that branch is the one that answered
bsd=\$(mktemp); trap 'rm -f "\$bsd"' EXIT
date() { case \${1:-} in
  -d) return 1 ;;
  -r) echo r >> "\$bsd"; e=\$2; shift 2; command date -d "@\$e" "\$@" 2>/dev/null || command date -r "\$e" "\$@" ;;
  *) command date "\$@" ;; esac; }
check "BSD date: done line after the last event"  '✻ Brewed for 2s · done 10:15 PM' 22:14 0
check "BSD date: done line in the same minute"    '✻ Brewed for 2s · done 10:15 PM' 22:15 0
check "BSD date: a stale done line doesn't count" '✻ Brewed for 2s · done 10:15 PM' 22:16 1
check "BSD date: a turn across midnight"          '✻ Brewed for 2s · done 12:01 AM' 23:59 0
check "BSD date: an AM time before a PM event"    '✻ Brewed for 2s · done 9:00 AM'  13:00 1
unset -f date
if [ "\$(wc -l < "\$bsd" | tr -d ' ')" = 5 ]; then pass=\$((pass + 1)); echo "  ok    the five BSD checks each read the time with date -r"
else fail=\$((fail + 1)); echo "  FAIL  date -r ran \$(wc -l < "\$bsd" | tr -d ' ') times, want 5"; fi
echo "== \$pass passed, \$fail failed"
[ "\$fail" = 0 ]
EOF
