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

echo "== the runner names no tools/ file, which a published copy lacks"
grep -nE 'tools/|unit-guard' "$runner" >/dev/null && bad "run-tests.sh names a file under tools/: $(grep -nE 'tools/|unit-guard' "$runner" | cut -c1-80)" || ok "it names none"

echo "== the call sites run it"
root="$(cd "$(dirname "$0")/.." && pwd)"
[ "$(grep -c 'run-tests.sh' "$root/.github/workflows/tests.yml")" = 1 ] && ok "tests.yml calls run-tests.sh once" || bad "tests.yml does not call run-tests.sh exactly once"
[ "$(sed -n 1p "$root/.github/workflows/tests.yml")" = "name: CI" ] && ok "the workflow is named CI, so its badge reads CI" || bad "tests.yml line 1 is not 'name: CI'"
on=$(awk '/^on:/ {on=1; next} /^[^ ]/ {on=0} on' "$root/.github/workflows/tests.yml")
! grep -qx 'on:' "$root/.github/workflows/tests.yml" || grep -qE '^  push:' <<<"$on" && bad "tests.yml still runs on a push (or its on: is not the block form this check reads)" || ok "tests.yml has no push trigger"
grep -qE '^  pull_request:' <<<"$on" && ok "and it runs on a pull request" || bad "tests.yml has no pull_request trigger"
# a release branch takes pull requests too; the whole on: block is compared, so a push trigger or another filter fails it
want=$'  pull_request:\n    branches: [main, \'release/**\']'
if [ "$on" = "$want" ]; then ok "it runs on a pull request into main or a release branch, and on nothing else"; else bad "tests.yml's on: block is not pull_request into main and release/**: $on"; fi
grep -q 'for t in' "$root/.github/workflows/tests.yml" && bad "tests.yml still has the inline loop" || ok "and the inline loop is gone"
grep -q 'bash run-tests.sh' "$root/CONTRIBUTING.md" && ok "CONTRIBUTING.md tells a contributor to run it" || bad "CONTRIBUTING.md does not name run-tests.sh"
# how a change gets in: the section is read from its heading to the next level-two heading or the end of the file
section=$(awk '/^## / {s = ($0 == "## How a change gets in"); next} s' "$root/CONTRIBUTING.md")
# shellcheck disable=SC2016  # the backticks are Markdown and must stay literal
for phrase in 'in your fork' 'into `main`' '`release/X.Y.Z`'; do
  if grep -qF -- "$phrase" <<<"$section"; then ok "CONTRIBUTING.md's way in names $phrase"; else bad "CONTRIBUTING.md has no 'How a change gets in' section naming $phrase"; fi
done
grep -q 'bash run-tests.sh' "$root/tests/README.md" && ok "tests/README.md has the Run them command" || bad "tests/README.md does not name run-tests.sh"
echo "== shards cover the plain run, with units first and live names never counted"
if python3 - "$runner" "$t" <<'PY'
import os
from pathlib import Path
import subprocess
import sys

runner, tmp = sys.argv[1:]
suite = Path(tmp) / "shard suite"
suite.mkdir()
env = dict(os.environ, LC_ALL="C", RUNNER_TRACE=str(Path(tmp) / "trace"))
errors = []

def check(condition, message):
    print(f"  {'ok   ' if condition else 'FAIL '} {message}")
    if not condition:
        errors.append(message)

def add(name):
    (suite / name).write_text('printf "%s\\n" "${0##*/}" >> "$RUNNER_TRACE"\n')

def run(*args):
    trace = Path(env["RUNNER_TRACE"])
    trace.unlink(missing_ok=True)
    result = subprocess.run(["bash", runner, *args], env=env, text=True, capture_output=True)
    names = trace.read_text().splitlines() if trace.exists() else []
    return result, names

units = ["unit-a.sh", "unit-z.sh"]
others = ["a.sh", "d.sh", "m.sh", "p.sh", "s.sh", "v.sh", "y.sh"]
for name in units + others + ["live.sh", "cloud-live.sh"]:
    add(name)
(suite / "sub").mkdir()
(suite / "sub" / "unit-nested.sh").write_text('exit 1\n')
for round_number, additions in enumerate([[], ["0-before.sh", "h with space.sh", "zz-after.sh"]], 1):
    for name in additions:
        add(name)
    others = sorted(others + additions)
    plain, plain_names = run(str(suite))
    check(plain.returncode == 0 and plain_names == units + others,
          f"plain fixture {round_number}: exact unit-first list and live exclusions")
    check(plain.stdout.splitlines() == [f"ok    {name}" for name in plain_names],
          f"plain fixture {round_number}: output stays unchanged")
    together = []
    for k in range(1, 5):
        result, names = run("--shard", f"{k}/4", str(suite))
        expected = units + others[k - 1::4]
        check(result.returncode == 0 and names == expected,
              f"valid shard {k}/4 fixture {round_number}: exact membership, units first, live names not counted"
              f" (exit {result.returncode}, got {names!r}, want {expected!r})")
        check(result.stdout.splitlines() == [f"ok    {name}" for name in expected],
              f"shard {k}/4 fixture {round_number}: output names only selected tests")
        together.extend(name for name in names if not name.startswith("unit-"))
    check(sorted(together) == plain_names[len(units):],
          f"fixture {round_number}: shard union matches the plain run exactly once")

for value in ["0/4", "5/4", "x", "1/0", "1/2/3", "-1/4", "1/x", "1/", "1/4x",
              "1+1/4", "999999999999999999999999/4"]:
    result, names = run("--shard", value, str(suite))
    check(result.returncode == 64 and not names and not result.stdout,
          f"invalid shard {value!r}: exit 64 before any test")
result, names = run("--shard")
check(result.returncode == 64 and not names, "missing shard value: exit 64 before any test")
result, names = run("--shard", "1/1", str(suite))
check(result.returncode == 0 and names == units + others, "1/1 runs the whole offline fixture")
result, names = run("--shard", "12/12", str(suite))
check(result.returncode == 0 and names == units, "an empty non-unit shard still runs its units")

# Keep skip/fail semantics on the shard path too, including a selected filename with a space.
(suite / "0-before.sh").write_text('echo "selected failure"\nexit 1\n')
result, _ = run("--shard", "1/4", str(suite))
check(result.returncode == 1 and "FAIL  0-before.sh" in result.stdout and "selected failure" in result.stdout,
      "a selected shard failure keeps exit 1 and its output")
(suite / "0-before.sh").write_text('exit 2\n')
result, _ = run("--shard", "1/4", str(suite))
check(result.returncode == 0 and "SKIP  0-before.sh" in result.stdout, "a shard skip keeps SKIP and exit 0")

# No folder keeps the runner-relative default, even when called from another directory.
copy = Path(tmp) / "runner copy"
(copy / "tests").mkdir(parents=True)
(copy / "run-tests.sh").write_bytes(Path(runner).read_bytes())
(copy / "tests" / "unit-default.sh").write_text('exit 0\n')
result = subprocess.run(["bash", str(copy / "run-tests.sh"), "--shard", "1/4"],
                        cwd=tmp, env=env, text=True, capture_output=True)
check(result.returncode == 0 and result.stdout == "ok    unit-default.sh\n", "shards keep the default folder beside the runner")
sys.exit(bool(errors))
PY
then ok "shard allocation and argument guards"; else bad "shard allocation or argument guards failed"; fi

echo "== the public workflow splits four ways and keeps one required tests gate"
if python3 - "$root/.github/workflows/tests.yml" <<'PY'
import os
from pathlib import Path
import re
import subprocess
import sys

text = Path(sys.argv[1]).read_text()
errors = []

def check(condition, message):
    print(f"  {'ok   ' if condition else 'FAIL '} {message}")
    if not condition:
        errors.append(message)

# Read the workflow's block form and execute its own shell script. This checks
# the fields we use; GitHub still has to validate and run the whole workflow.
starts = list(re.finditer(r"^  ([\w-]+):\s*$", text, re.M))
jobs = {match[1]: text[match.end():starts[i + 1].start() if i + 1 < len(starts) else len(text)]
        for i, match in enumerate(starts) if match.start() > text.index("jobs:")}
shards = jobs.get("shards", "")
gate = jobs.get("tests", "")
matrix = re.search(r"^        shard: \[([^\]]+)\]$", shards, re.M)
parts = [part.strip() for part in matrix[1].split(",")] if matrix else []
check(parts == ["1", "2", "3", "4"], "workflow matrix lists exactly parts 1 to 4")
call = re.search(r"^        run: bash run-tests\.sh --shard \$\{\{ matrix\.shard \}\}/(\d+)$", shards, re.M)
check(bool(call) and int(call[1]) == len(parts) == 4, "workflow shard denominator matches the four-part matrix")
check(bool(re.search(r"^      fail-fast: false$", shards, re.M)), "a failed shard does not cancel its siblings")
check(not re.search(r"continue-on-error:", shards + gate), "shard and gate failures are not ignored")
for name, body in [("shards", shards), ("tests", gate)]:
    cap = re.search(r"^    timeout-minutes: (\d+)$", body, re.M)
    check(bool(cap) and 0 < int(cap[1]) <= 60, f"{name} job has a bounded time cap")
names = []
for name, body in jobs.items():
    explicit = re.search(r"^    name: (.+)$", body, re.M)
    names.append(explicit[1] if explicit else name)
check(names.count("tests") == 1 and "tests" in jobs, "one final check is named exactly tests")
check(bool(re.search(r"^    needs: shards$", gate, re.M)), "tests gate depends on the matrix job")
repository_guard = "github.repository == 'jerrydboonstra/remote-session'"
condition = re.search(r"^    if: (.+)$", gate, re.M)
check(bool(condition) and condition[1] == "${{ always() && " + repository_guard + " }}",
      "tests gate has the exact always condition and repository guard")
check(not re.search(r"^ {6,}(?:- )?if:", shards + gate, re.M),
      "no step in either job can skip the tests or result gate")
check(repository_guard in shards and bool(condition) and repository_guard in condition[1],
      "both jobs retain the public-repository guard")
binding = re.search(r"^          SHARD_RESULT: \$\{\{ needs\.shards\.result \}\}$", gate, re.M)
check(bool(binding), "gate input is the actual combined matrix result")
scripts = re.findall(r"^        run: (.+)$", gate, re.M)
check(len(scripts) == 1 and scripts[0] != "|", "the gate has one directly executable shell script")
if binding and len(scripts) == 1 and scripts[0] != "|":
    # GitHub aggregates the four matrix jobs into needs.shards.result, so the
    # gate receives one combined result rather than four independent values.
    for value in ["success", "failure", "cancelled", "skipped", "", "unknown", "SUCCESS"]:
        result = subprocess.run(["bash", "-e", "-o", "pipefail", "-c", scripts[0]],
                                env=dict(os.environ, SHARD_RESULT=value), text=True, capture_output=True)
        check((result.returncode == 0) == (value == "success"),
              f"actual gate script: {value!r} exits {result.returncode}")
else:
    check(False, "actual gate script cannot be tested: no final result check exists")
sys.exit(bool(errors))
PY
then ok "workflow matrix and final gate"; else bad "workflow matrix or final gate failed"; fi

echo "== sharding preserves each test's locale"
if python3 - "$runner" "$t" <<'PY'
import os
from pathlib import Path
import subprocess
import sys

runner, tmp = sys.argv[1:]
suite = Path(tmp) / "locale suite"
suite.mkdir()
(suite / "integration-locale.sh").write_text('printf "%s|%s\\n" "${LC_ALL-unset}" "${LANG-unset}" > "$RUNNER_LOCALE"\n')
record = Path(tmp) / "locale record"
errors = []
for value in [None, "POSIX"]:
    env = dict(os.environ, LANG="C", RUNNER_LOCALE=str(record))
    env.pop("LC_ALL", None)
    if value is not None:
        env["LC_ALL"] = value
    seen = []
    for args in [[], ["--shard", "1/1"]]:
        record.unlink(missing_ok=True)
        result = subprocess.run(["bash", runner, *args, str(suite)], env=env, text=True, capture_output=True)
        seen.append(record.read_text() if record.exists() else "missing")
        if result.returncode:
            errors.append(result.stderr)
    expected = f"{value if value is not None else 'unset'}|C\n"
    matches = seen == [expected, expected]
    print(f"  {'ok   ' if matches else 'FAIL '} plain and shard preserve LC_ALL={value!r}, LANG=C: {seen!r}")
    if not matches:
        errors.append(repr(seen))
sys.exit(bool(errors))
PY
then ok "plain and shard test locales match"; else bad "sharding changed a test's locale"; fi
rs_summary
