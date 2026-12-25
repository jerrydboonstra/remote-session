#!/usr/bin/env bash
# integration-usage.sh: `usage [--json]` prints the plan's 5-hour and weekly use that the status mod last recorded on the host:
# of every <name>.status file in the state folder, the one with the newest usage_at (a file with no usage keys, or one that is not
# whole, is skipped), as `usage on <host>`, a line a window and `read <age> ago, from session <name>`. A window whose reset has
# passed says so and shows no figure; one the mod never got says `not reported`. No reading at all: nothing on stdout, one line on
# stderr, exit 5; a bad flag exits 64 before any ssh. A fake ssh runs the host script here and logs each call. No tmux, no claude.
# Times are the caller's (TZ=UTC here). Runs offline. Usage: tests/integration-usage.sh
# shellcheck disable=SC1091,SC2015,SC2086,SC2154  # the sourced helpers define t; `&& ok || bad` is this folder's idiom; $a is a flag or empty
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host TZ=UTC LC_ALL=C
S=$HOME/.local/state/remote-session
mkdir -p "$HOME/runs" "$S" "$t/bin"
rs_fake_ssh
# the fake ssh from the helpers, logging each call, so "before any ssh" can be seen
mv "$t/bin/ssh" "$t/bin/ssh.real"
printf '#!/usr/bin/env bash\necho call >> "%s/ssh.log"\nexec "%s/bin/ssh.real" "$@"\n' "$t" "$t" > "$t/bin/ssh"; chmod +x "$t/bin/ssh"
now=$(date +%s)
# status <name> <usage_at> <5h> <5h reset> <7d> <7d reset> [seq end]: a status file as the mod writes it
status() {
  printf 'state=idle\nsession_id=%s\nwritten=%s\nusage_5h=%s\nusage_5h_reset=%s\nusage_7d=%s\nusage_7d_reset=%s\nusage_at=%s\nseq=%s\nend=%s\n' \
    "$1" "$now" "$3" "$4" "$5" "$6" "$2" "${7:-5}" "${8:-${7:-5}}" > "$S/$1.status"
}
run() { # <args>: stdout in $out, stderr in $err, exit in $rc
  "$ROOT/bin/remote-session" "$@" > "$t/out" 2> "$t/err"; rc=$?; out=$(<"$t/out"); err=$(<"$t/err")
}
jget() { python3 -I -c 'import json,sys; d=json.load(sys.stdin)
for k in sys.argv[1].split("."): d=d[k]
print("null" if d is None else str(d).lower() if isinstance(d, bool) else d)' "$1" <<<"$out" 2>/dev/null || echo "(no json)"; }
r5=$((now + 7830)) r7=$((now + 2 * 86400 + 3600))

echo "== no reading: nothing on stdout, one line on stderr, exit 5, in both forms"
for a in "" --json; do
  run usage $a
  [ "$rc" = 5 ] && [ -z "$out" ] && grep -q '^no reading: a running session on this host has to finish one turn first' <<<"$err" && [ "$(grep -c . <<<"$err")" = 1 ] &&
    ok "no status file ${a:+($a)}: exit 5, stderr only" || bad "no file $a: rc $rc out '$out' err '$err'"
done
status oldname "" "" "" "" "" ; sed -i.bak '/^usage_/d' "$S/oldname.status"; rm -f "$S/oldname.status.bak"
run usage
[ "$rc" = 5 ] && [ -z "$out" ] && ok "a file with no usage keys is skipped" || bad "keys-less file: rc $rc out '$out'"
status torn $((now - 10)) 77 "$r5" 88 "$r7" 5 4
run usage
[ "$rc" = 5 ] && [ -z "$out" ] && ok "a file that is not whole (seq 5, end 4) is skipped" || bad "torn file: rc $rc out '$out'"
rm -f "$S"/*.status
status tail $((now - 10)) 77 "$r5" 88 "$r7"; printf 'extra=1\n' >> "$S/tail.status"
run usage
[ "$rc" = 5 ] && [ -z "$out" ] && ok "a file whose end= is not its last line is skipped" || bad "end= not last: rc $rc out '$out'"
rm -f "$S"/*.status

echo "== two readings: the newer one, named; --json says the same"
status older $((now - 900)) 11 "$r5" 22 "$r7"
status newer $((now - 240)) 23.5 "$r5" 41 "$r7"
run usage
want5="  5-hour   23.5%   resets $(date -u -d "@$r5" +%H:%M 2>/dev/null || date -u -r "$r5" +%H:%M) (in 2h 10m)"
[ "$rc" = 0 ] && [ "$(sed -n 1p <<<"$out")" = 'usage on fake-host' ] && ok "first line: usage on fake-host" || bad "head: rc $rc: $out | $err"
[ "$(sed -n 2p <<<"$out")" = "$want5" ] && ok "the 5-hour line" || bad "5-hour line: '$(sed -n 2p <<<"$out")' want '$want5'"
grep -qE '^  weekly   41%   resets [A-Z][a-z]{2} [0-9]{2}:[0-9]{2}$' <<<"$out" && ok "the weekly line" || bad "weekly line: $out"
grep -qE '^  read 4m ago, from session newer$' <<<"$out" && ok "age and session named" || bad "read line: $out"
! grep -q 'older\|11%\|22%' <<<"$out" && ok "the older reading is not shown" || bad "older reading shown: $out"
run usage --json
[ "$rc" = 0 ] && [ "$(jget five_hour.percent)" = 23.5 ] && [ "$(jget five_hour.resets_at)" = "$r5" ] && [ "$(jget five_hour.reset_since)" = false ] &&
  [ "$(jget seven_day.percent)" = 41 ] && [ "$(jget seven_day.resets_at)" = "$r7" ] && [ "$(jget session)" = newer ] &&
  [ "$(jget read_at)" = "$((now - 240))" ] && ok "--json: the same facts, times in epoch seconds" || bad "--json: rc $rc: $out | $err"
age=$(jget age_s); [[ $age =~ ^[0-9]+$ ]] && [ "$age" -ge 240 ] && [ "$age" -lt 300 ] && ok "--json age_s is the host's clock, not below 0" || bad "age_s '$age'"

echo "== a window whose reset has passed, and a window never reported"
status newer $((now - 240)) 23.5 $((now - 60)) "" ""
run usage
grep -q '^  5-hour   reset since this reading$' <<<"$out" && ok "a passed reset says so, with no figure" || bad "passed reset: $out"
grep -q '^  weekly   not reported$' <<<"$out" && ok "a window with no figure says not reported" || bad "not reported: $out"
! grep -q '23.5' <<<"$out" && ok "the old figure is gone" || bad "old figure shown: $out"
run usage --json
[ "$(jget five_hour.reset_since)" = true ] && [ "$(jget five_hour.percent)" = null ] && [ "$(jget seven_day.percent)" = null ] && [ "$(jget seven_day.resets_at)" = null ] &&
  ok "--json: reset_since true, percent null, an unreported window null" || bad "--json passed/missing: $out"
status newer $((now - 240)) 5 "" 9 ""
run usage
grep -qE '^  5-hour   5%$' <<<"$out" && ok "a missing reset time leaves that part out" || bad "no reset time: $out"

echo "== a weekly reset that has passed"
status newer $((now - 240)) 23.5 "$r5" 41 $((now - 30))
run usage
grep -q '^  weekly   reset since this reading$' <<<"$out" && ok "a passed weekly reset says so, with no figure" || bad "passed weekly reset: $out"
run usage --json
[ "$(jget seven_day.reset_since)" = true ] && [ "$(jget seven_day.percent)" = null ] && [ "$(jget five_hour.percent)" = 23.5 ] &&
  ok "--json: seven_day reset_since true, percent null; five_hour untouched" || bad "--json passed weekly: $out"

echo "== a usage_at in the future: an hour ahead is skipped, 60 s ahead is used with age 0"
rm -f "$S"/*.status
status good $((now - 600)) 12 "$r5" 34 "$r7"
status ahead $((now + 3600)) 99 "$r5" 99 "$r7"
run usage
grep -q 'from session good$' <<<"$out" && ! grep -q 99 <<<"$out" && ok "a file an hour ahead of the host clock is skipped" || bad "an hour ahead: rc $rc: $out"
status ahead $((now + 60)) 99 "$r5" 99 "$r7"
run usage --json
[ "$(jget session)" = ahead ] && [ "$(jget age_s)" = 0 ] && ok "a file 60 s ahead is used, and age_s is 0" || bad "60 s ahead: session $(jget session) age $(jget age_s): $out"

echo "== an over-long number, or a leading zero, is not a reading"
rm -f "$S"/*.status
status good $((now - 600)) 12 "$r5" 34 "$r7"
status long $((now - 5)) 99 "$r5" 99 "$r7"; sed -i.bak 's/^usage_at=.*/usage_at=9999999999999999999999/' "$S/long.status"; rm -f "$S/long.status.bak"
run usage
grep -q 'from session good$' <<<"$out" && ! grep -q 99 <<<"$out" && ok "an over-long usage_at is skipped for the older good file" || bad "over-long usage_at: rc $rc: $out"
rm -f "$S/long.status"
status zero $((now - 5)) 99 "$r5" 99 "$r7"; sed -i.bak 's/^usage_at=.*/usage_at=0008/' "$S/zero.status"; rm -f "$S/zero.status.bak"
run usage
grep -q 'from session good$' <<<"$out" && ok "a usage_at with a leading zero is skipped" || bad "leading zero: rc $rc: $out"

echo "== a newest file whose usage_at is not a number is skipped for the older good one"
rm -f "$S"/*.status
status good $((now - 600)) 12 "$r5" 34 "$r7"
status junk $((now - 5)) 99 "$r5" 99 "$r7"; sed -i.bak 's/^usage_at=.*/usage_at=soon/' "$S/junk.status"; rm -f "$S/junk.status.bak"
run usage
grep -q 'from session good$' <<<"$out" && ! grep -q 99 <<<"$out" && ok "the file with usage_at=soon is skipped" || bad "junk usage_at: rc $rc: $out"

echo "== a host answer that can't be read, and ssh failing: exit 5, stdout empty"
mkdir -p "$t/odd"; printf '#!/usr/bin/env bash\necho "rs-usage: nonsense"\n' > "$t/odd/ssh"; chmod +x "$t/odd/ssh"
PATH=$t/odd:$PATH run usage
[ "$rc" = 5 ] && [ -z "$out" ] && grep -q "answer to usage couldn't be read" <<<"$err" && ok "an unreadable answer: exit 5, nothing on stdout" || bad "odd answer: rc $rc out '$out' err '$err'"
PATH=$t/odd:$PATH run usage --json
[ "$rc" = 5 ] && [ -z "$out" ] && ok "an unreadable answer with --json: exit 5, nothing on stdout" || bad "odd answer --json: rc $rc out '$out'"
mkdir -p "$t/dead"; printf '#!/usr/bin/env bash\nexit 255\n' > "$t/dead/ssh"; chmod +x "$t/dead/ssh"
PATH=$t/dead:$PATH run usage
[ "$rc" = 5 ] && [ -z "$out" ] && grep -q 'ssh to fake-host failed' <<<"$err" && ok "ssh failing: exit 5, nothing on stdout" || bad "ssh failed: rc $rc out '$out' err '$err'"

echo "== capabilities names usage, with no host set"
out=$(env -u REMOTE_SESSION_HOST "$ROOT/bin/remote-session" capabilities 2>&1); rc=$?
[ "$rc" = 0 ] && grep -qx usage <<<"$out" && ok "capabilities prints usage with no host" || bad "capabilities: rc $rc: $out"

echo "== a bad flag exits 64 before any ssh"
rm -f "$t/ssh.log"
for a in "--bogus" "--json extra" "extra"; do
  run usage $a
  [ "$rc" = 64 ] && [ -z "$out" ] && ok "usage $a: exit 64" || bad "usage $a: rc $rc out '$out'"
done
[ ! -e "$t/ssh.log" ] && ok "no ssh call for a bad argument" || bad "ssh was called $(wc -l < "$t/ssh.log") time(s)"
rs_summary
