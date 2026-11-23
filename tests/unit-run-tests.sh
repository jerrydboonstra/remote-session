#!/usr/bin/env bash
# unit-run-tests.sh: run-tests.sh (the plugin root's offline test loop, which the public repo's workflow and CONTRIBUTING call)
# runs every *.sh directly in a folder except live.sh and cloud-live.sh, unit-* first. A test that exits 0 prints "ok", one that
# exits 2 prints "SKIP", any other exit prints "FAIL" with the tail of its output, and the run exits 1 when any failed, else 0.
# The fakes are three tiny scripts and a live.sh that would fail, in a temp folder. Runs offline, starts no tmux, ssh or claude.
# Usage: tests/unit-run-tests.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
runner="$(cd "$(dirname "$0")/.." && pwd)/run-tests.sh"
rs_tmpdir

echo "== the runner exists"
[ -f "$runner" ] && ok "run-tests.sh sits at the plugin root" || { bad "no run-tests.sh at the plugin root"; rs_summary; exit 1; }

echo "== a folder of three fake tests and the live scripts"
d="$t/fakes"; mkdir -p "$d/sub"
printf '#!/usr/bin/env bash\nexit 0\n' > "$d/unit-pass.sh"
printf '#!/usr/bin/env bash\nexit 2\n' > "$d/integration-skip.sh"
printf '#!/usr/bin/env bash\necho "boom line"\nexit 1\n' > "$d/functional-fail.sh"
printf '#!/usr/bin/env bash\necho live ran > "%s/live-ran"\nexit 1\n' "$t" > "$d/live.sh"
cp "$d/live.sh" "$d/cloud-live.sh"
cp "$d/live.sh" "$d/sub/unit-sub.sh"
out=$(bash "$runner" "$d" 2>&1); rc=$?
echo "$out" | grep -qE '^ok +unit-pass\.sh' && ok "exit 0 prints ok" || bad "no ok line: $out"
echo "$out" | grep -qE '^SKIP +integration-skip\.sh' && ok "exit 2 prints SKIP" || bad "no SKIP line: $out"
echo "$out" | grep -qE '^FAIL +functional-fail\.sh' && ok "any other exit prints FAIL" || bad "no FAIL line: $out"
echo "$out" | grep -q 'boom line' && ok "a FAIL shows the test's output" || bad "no output tail: $out"
mkdir -p "$t/long"; printf '#!/usr/bin/env bash\necho "  FAIL  early check broke"\nfor i in $(seq 40); do echo "  ok    later check $i"; done\nexit 1\n' > "$t/long/functional-longfail.sh"
out2=$(bash "$runner" "$t/long" 2>&1)
echo "$out2" | grep -q 'early check broke' && ok "a FAIL line is shown even when more than 20 lines follow it" || bad "an early FAIL line was cut with the tail: $(echo "$out2" | tail -n 5)"
printf '#!/usr/bin/env bash\necho "  FAIL  early check broke"\necho "  the second line says why"\nfor i in $(seq 40); do echo "  ok    later check $i"; done\nexit 1\n' > "$t/long/functional-longfail.sh"
out2=$(bash "$runner" "$t/long" 2>&1)
echo "$out2" | grep -q 'the second line says why' && ok "the line after a FAIL line is shown too" || bad "the line after an early FAIL line was cut: $(echo "$out2" | tail -n 5)"
mkdir -p "$t/xdg"; printf '#!/usr/bin/env bash\n[ -z "${XDG_CONFIG_HOME+x}" ] || { echo "  FAIL  XDG_CONFIG_HOME is set: $XDG_CONFIG_HOME"; exit 1; }\nexit 0\n' > "$t/xdg/functional-xdg.sh"
out3=$(XDG_CONFIG_HOME=$t/runner-config bash "$runner" "$t/xdg" 2>&1); rc3=$?
[ "$rc3" = 0 ] && echo "$out3" | grep -qE '^ok +functional-xdg\.sh' && ok "a test runs with XDG_CONFIG_HOME cleared, though the caller exports it" || bad "XDG_CONFIG_HOME reached a test: $out3"
[ "$rc" = 1 ] && ok "the run exits 1 when a test failed" || bad "exit was $rc, wanted 1"
[ ! -e "$t/live-ran" ] && ok "live.sh, cloud-live.sh and subfolders are not run" || bad "a live script or a subfolder test ran"
echo "$out" | grep -q 'live\.sh\|unit-sub' && bad "a skipped script was named: $out" || ok "and none is named"
first=$(echo "$out" | grep -E '^(ok|SKIP|FAIL) ' | head -1)
case "$first" in *unit-pass.sh*) ok "the unit tier runs first" ;; *) bad "first line was: $first" ;; esac

echo "== all passing exits 0"
rm "$d/functional-fail.sh"
bash "$runner" "$d" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok "no failure exits 0" || bad "exit was $rc, wanted 0"

echo "== REMOTE_SESSION_HOST defaults to local and an outer value stays"
printf '#!/usr/bin/env bash\necho "$REMOTE_SESSION_HOST" > "%s/host"\n' "$t" > "$d/unit-host.sh"
env -u REMOTE_SESSION_HOST bash "$runner" "$d" >/dev/null 2>&1
[ "$(cat "$t/host" 2>/dev/null)" = local ] && ok "unset becomes local" || bad "host was: $(cat "$t/host" 2>/dev/null)"
REMOTE_SESSION_HOST=elsewhere bash "$runner" "$d" >/dev/null 2>&1
[ "$(cat "$t/host" 2>/dev/null)" = elsewhere ] && ok "a set value stays" || bad "host was: $(cat "$t/host" 2>/dev/null)"
echo "== a failing test with a space in its name, and a folder under a parent named unit-*, are still run"
w="$t/unit-parent/with space"; mkdir -p "$w"
printf '#!/usr/bin/env bash\nexit 0\n' > "$w/unit-pass.sh"
printf '#!/usr/bin/env bash\necho "spaced boom"\nexit 1\n' > "$w/integration with spaces.sh"
printf '#!/usr/bin/env bash\necho "plain boom"\nexit 1\n' > "$w/functional-plain.sh"
out=$(bash "$runner" "$w" 2>&1); rc=$?
echo "$out" | grep -qE '^FAIL +integration with spaces\.sh' && ok "a spaced name is run and prints FAIL" || bad "spaced test dropped: $out"
echo "$out" | grep -qE '^FAIL +functional-plain\.sh' && ok "a non-unit test under a unit-* parent folder is run" || bad "non-unit test dropped under a unit-* parent: $out"
[ "$rc" = 1 ] && ok "and the run exits 1" || bad "exit was $rc, wanted 1"

# the helper names are built in pieces so this script holds no line the guard itself would read as a fake
fn="rs_fake_""ssh"; sshbin="ss""h"
g="$t/guarded"; mkdir -p "$g"
printf '#!/usr/bin/env bash\n%s\nexit 0\n' "$fn" > "$g/unit-makes-fake.sh"
printf '#!/usr/bin/env bash\n%s localhost true\nexit 0\n' "$sshbin" > "$g/unit-calls-ssh.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > "$g/unit-clean.sh"
plugin_root="$(cd "$(dirname "$0")/.." && pwd)"; top=$(cd "$plugin_root/../.." 2>/dev/null && pwd)
if [ -n "$top" ] && [ "$top/plugins/$(basename "$plugin_root")" -ef "$plugin_root" ]; then
echo "== the unit tier runs under tools/unit-guard, as make test runs it"
  out=$(bash "$runner" "$g" 2>&1); rc=$?
  echo "$out" | grep -qE '^FAIL +unit-makes-fake\.sh' && ok "a unit test that makes a fake ssh prints FAIL" || bad "the fake-ssh unit test was not failed: $out"
  echo "$out" | grep -q 'unit tier rule' && ok "the FAIL shows the guard's unit tier rule line" || bad "no unit tier rule line: $out"
  echo "$out" | grep -qE '^FAIL +unit-calls-ssh\.sh' && ok "a unit test that runs ssh prints FAIL" || bad "the ssh-calling unit test was not failed: $out"
  echo "$out" | grep -qE '^ok +unit-clean\.sh' && ok "a clean unit test still prints ok" || bad "the clean unit test did not print ok: $out"
  [ "$rc" = 1 ] && ok "and the run exits 1" || bad "exit was $rc, wanted 1"
else
  echo "skip: guarded mode needs the dev repo's tools/unit-guard"
fi
echo "== without tools/unit-guard (the plugin on its own) the unit tier runs on plain bash, and one line says so"
alone="$t/alone/plugin"; mkdir -p "$alone" "$t/alone/tests"; cp "$runner" "$alone/run-tests.sh"
# only the two that start nothing: with no guard the ssh-calling one would really run ssh
cp "$g/unit-makes-fake.sh" "$g/unit-clean.sh" "$t/alone/tests/"
out=$(bash "$alone/run-tests.sh" "$t/alone/tests" 2>&1); rc=$?
echo "$out" | grep -q 'unit-guard not found: unit tier unguarded' && ok "it says the unit tier is unguarded" || bad "no unguarded line: $out"
echo "$out" | grep -qE '^ok +unit-makes-fake\.sh' && ok "the fake-ssh unit test runs on plain bash there" || bad "unguarded run did not pass the fake-ssh unit test: $out"
echo "$out" | grep -q 'unit-guard not found' && [ "$(echo "$out" | grep -c 'unit-guard not found')" = 1 ] && ok "and says it once" || bad "the unguarded line was not printed exactly once"

echo "== the call sites run it"
root="$(cd "$(dirname "$0")/.." && pwd)"
[ "$(grep -c 'run-tests.sh' "$root/.github/workflows/tests.yml")" = 1 ] && ok "tests.yml calls run-tests.sh once" || bad "tests.yml does not call run-tests.sh exactly once"
[ "$(sed -n 1p "$root/.github/workflows/tests.yml")" = "name: CI" ] && ok "the workflow is named CI, so its badge reads CI" || bad "tests.yml line 1 is not 'name: CI'"
grep -q 'for t in' "$root/.github/workflows/tests.yml" && bad "tests.yml still has the inline loop" || ok "and the inline loop is gone"
grep -q 'bash run-tests.sh' "$root/CONTRIBUTING.md" && ok "CONTRIBUTING.md tells a contributor to run it" || bad "CONTRIBUTING.md does not name run-tests.sh"
grep -q 'bash run-tests.sh' "$root/tests/README.md" && ok "tests/README.md has the Run them command" || bad "tests/README.md does not name run-tests.sh"
rs_summary
