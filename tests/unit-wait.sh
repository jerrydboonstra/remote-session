#!/usr/bin/env bash
# unit-wait.sh: rs_wait_file (tests/lib/common.sh) waits for a file to exist, polling every 0.1 seconds up to a cap in seconds
# (default 10, a second argument overrides). It returns 0 as soon as the file is there, and when the cap runs out it prints a
# FAIL line naming the file, records the failure, and returns 1. Files only: the pane form is integration-wait-pane.sh.
# A helper's failure is counted by the helper itself (a caller adds no `|| bad`); the checks that run it in $( ) or a subshell
# read its output and exit status instead, since the count stays in the subshell. Runs offline, starts no tmux, ssh or claude. Usage: tests/unit-wait.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
rs_tmpdir

echo "== a file that is already there"
: > "$t/there"
rs_wait_file "$t/there" 5 && ok "it returns 0 at once"

echo "== a file that appears while it waits"
( sleep 0.4; : > "$t/later" ) &   # hold: the file shows up after a delay the wait must cover
start=$SECONDS
rs_wait_file "$t/later" 5 && ok "it returns 0 once the file shows"
[ $((SECONDS - start)) -le 2 ] && ok "and does not wait out the cap" || bad "it took $((SECONDS - start)) seconds for a file that came in 0.4"
wait

echo "== a file that never appears"
start=$SECONDS
out=$(rs_wait_file "$t/never-comes" 1); rc=$?
elapsed=$((SECONDS - start))
[ "$rc" = 1 ] && ok "it returns 1" || bad "it returned $rc"
[ "$elapsed" -le 4 ] && ok "within its cap (took $elapsed seconds for a cap of 1)" || bad "it took $elapsed seconds for a cap of 1"
grep -q 'FAIL' <<<"$out" && grep -q "$t/never-comes" <<<"$out" && ok "and prints a FAIL line naming the file" || bad "the output does not name the file: $out"

echo "== the failure counts against the test"
( before=$fail; rs_wait_file "$t/never-comes" 1 >/dev/null; [ "$fail" = $((before + 1)) ] ) && ok "a timeout is recorded in the fail count" || bad "a timeout left the fail count at zero"

echo "== rs_wait_pane reads with tmux -u"
# the flag does not change what capture-pane shows on tmux 3.6 (probed: all four server and reader combinations read the same), so
# no run can pin it; this reads the function's text, as unit-tm-guard does for the production calls
body=$(sed -n '/^rs_wait_pane() {/,/^}/p' "$(dirname "$0")/lib/common.sh")
calls=$(grep -c 'tmux ' <<<"$body"); withu=$(grep -c 'tmux -u ' <<<"$body")
[ "$calls" -ge 1 ] && [ "$calls" = "$withu" ] && ok "every tmux call in it passes -u ($withu of $calls)" || bad "$withu of $calls tmux calls in rs_wait_pane pass -u"

echo "== no cap given"
grep -qE 'cap=\$\{[0-9]+:-10\}|cap=\$\{2:-10\}' "$(dirname "$0")/lib/common.sh" && ok "the default cap is 10 seconds" || bad "common.sh sets no 10-second default cap"

rs_summary
