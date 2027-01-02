#!/usr/bin/env bash
# run-tests.sh: the offline tests, one line each. Usage: bash run-tests.sh [--shard K/N] [--bash <path or name>] [folder]
# Targets bash 3.2 too, for contributors on Macs. Every shard runs all unit tests, then every Nth non-unit test by name,
# starting with the Kth (1-based). live.sh and cloud-live.sh are excluded before counting. K and N are positive integers
# of at most nine digits, with K <= N; invalid shard arguments exit 64 before any test runs. --bash picks the bash that
# runs each test file (a path, or a name looked up on PATH; without it, the first bash on PATH) and puts it first on PATH.
# The first line names it ("bash 3.2.57(1)-release at /bin/bash"); one that isn't there or doesn't print a bash version
# exits 64 before any test runs.
# Runs every *.sh directly in the folder (default: tests/ beside this script; subfolders are not read), the unit-* scripts
# first, except live.sh and cloud-live.sh, which drive real Claude Code and spend your plan. A test that exits 0 prints "ok"
# when its last "N passed, M failed" line counts at least one check and no failure, and "FAIL" with the reason otherwise;
# one that exits 2 prints "SKIP" and its reason (its last line that isn't blank or a results line), unless bash
# reported a syntax error in it, which is a FAIL; any other exit prints "FAIL", the test's own FAIL lines, each with the line after it (up to 20 lines) and the last 20 lines of its output. Exits 1 when any
# test failed, else 0. REMOTE_SESSION_HOST is "local" unless you set it. Each test runs with XDG_CONFIG_HOME cleared. Needs bash, tmux, git and python3.
# shellcheck disable=SC2016  # single-quoted code is for the bash under test, which expands it
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1007  # shard= and tb= are empty values on purpose
shard= sk=1 sn=1 tb=
while :; do
  case ${1:-} in
  --shard)
    shard=${2:-}
    if [[ ! $shard =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]]; then
      echo "run-tests.sh: expected --shard K/N with 1 <= K <= N" >&2; exit 64
    fi
    sk=${BASH_REMATCH[1]} sn=${BASH_REMATCH[2]}
    # Bound the values before shell arithmetic, so an oversized argument cannot wrap around.
    if [ "${#sk}" -gt 9 ] || [ "${#sn}" -gt 9 ] || [ "$sk" -gt "$sn" ]; then
      echo "run-tests.sh: expected --shard K/N with 1 <= K <= N (at most nine digits each)" >&2; exit 64
    fi
    shift 2 ;;
  --bash)
    [ -n "${2:-}" ] || { echo "run-tests.sh: expected --bash <path or name>" >&2; exit 64; }
    tb=$2; shift 2 ;;
  *) break ;;
  esac
done
[ "$#" -le 1 ] || { echo "run-tests.sh: expected [--shard K/N] [--bash <path or name>] [folder], the folder last" >&2; exit 64; }
dir=${1:-$here/tests}
[ -d "$dir" ] || { echo "run-tests.sh: no folder $dir" >&2; exit 64; }
# the bash every test runs with: --bash's, else the first on PATH. It must run and say it is bash, or nothing runs
# it becomes an absolute path before anything links to it; a builtin such as echo has no path and is refused
tbp=$(command -v -- "${tb:-bash}" 2>/dev/null) || tbp=""
# shellcheck disable=SC1007  # CDPATH= runs that cd with CDPATH empty
case $tbp in /*) ;; */*) tbp=$(CDPATH= cd "${tbp%/*}" 2>/dev/null && pwd)/${tbp##*/} || tbp="" ;; *) tbp="" ;; esac
tv=""; [ -n "$tbp" ] && [ -f "$tbp" ] && [ -x "$tbp" ] && tv=$(unset BASH_ENV; "$tbp" -c 'echo "$BASH_VERSION"' 2>/dev/null </dev/null)
# a version number and nothing else: any program prints something for -c, as `--bash echo` would
vre='^[0-9]+\.[0-9]+[^[:space:]]*$'
[[ $tv =~ $vre ]] || { echo "run-tests.sh: ${tb:-bash} is not a bash that runs here" >&2; exit 64; }
export REMOTE_SESSION_HOST=${REMOTE_SESSION_HOST:-local}
out=$(mktemp -d) || exit 1
trap 'rm -rf "$out"' EXIT
# with --bash, a folder holding only a bash link goes first on PATH, so a test's own bash -c and #!/usr/bin/env bash use it
# too, unless the test sets PATH itself or starts a login shell (a Mac's /etc/profile puts the system's folders first again)
if [ -n "$tb" ]; then mkdir "$out/bin" && ln -s "$tbp" "$out/bin/bash" && export PATH="$out/bin:$PATH" || exit 1; fi
echo "bash $tv at $tbp"
fail=0
# results_why <output file>: empty when the test's last "N passed, M failed" line (rs_summary's, or with "== " before it)
# counts at least one check and no failure, else why not. A test that stops early, or never reaches its summary, can
# exit 0 having checked nothing: unit-status-reader.sh once passed on a Mac having run 0 of its 47 checks
results_why() {
  local line
  # -a and the C locale: a test's output can hold a NUL or bytes that aren't UTF-8 (a captured pane), which grep would call binary
  line=$(LC_ALL=C grep -aE '^(== )?[0-9]+ passed, [0-9]+ failed$' "$1" | tail -n 1)
  case $line in
    "") echo 'exited 0 but printed no "N passed, M failed" line' ;;
    *" 0 failed") case ${line#== } in "0 passed,"*) echo "exited 0 but ran no checks ($line)" ;; esac ;;
    *) echo "exited 0 but its results line says ${line##*, }" ;;
  esac
}
# syntax_why <test> <output file>: why a test that exited 2 is no skip: bash can't parse it, which also exits 2 (Apple's bash
# 3.2 couldn't parse four unit tests, and they showed as SKIP). Empty otherwise. bash -n gives the error, so no message's wording
# or language matters: its first line that starts with the test's path, since a warning about a locale bash can't load comes
# before it under bash's own name. That line must be in the output word for word: a test that skips before a line this bash
# can't parse, or that turns extglob on first, is still a skip
syntax_why() {
  local e line
  e=$(bash -n "$1" 2>&1) && return
  while IFS= read -r line; do
    [[ $line == "$1: "* ]] || continue
    ! LC_ALL=C grep -aqF -- "$line" "$2" || echo "exited 2 on a bash syntax error, which is no skip: ${line#"$1: "}"
    return
  done <<<"$e"
}
# skip_reason <output file>: the last line that isn't blank or a results line, as one printable line, without a leading
# "SKIP" the test printed itself
skip_reason() {
  local r
  r=$(LC_ALL=C grep -avE '^[[:space:]]*$|^(== )?[0-9]+ passed, [0-9]+ failed$' "$1" | tail -n 1 | LC_ALL=C tr -d '\000' | LC_ALL=C sed 's/[[:cntrl:]]/?/g')
  r=${r#"${r%%[![:space:]]*}"}
  case $r in "SKIP "*) r=${r#SKIP}; r=${r#"${r%%[![:space:]]*}"} ;; esac
  printf %s "${r:0:200}"
}
run_one() {
  local t=$1 name rc=0 why="" reason
  [ -f "$t" ] || return 0
  name=${t##*/}
  case "$name" in live.sh|cloud-live.sh) return 0 ;; esac
  # a new file each time: a child the last test left running still writes to the old one, and this file decides ok or FAIL
  rm -f "$out/out.txt"
  # a test that fakes HOME must not read the runner's config folder, so XDG_CONFIG_HOME is cleared for each one
  env -u XDG_CONFIG_HOME bash "$t" > "$out/out.txt" 2>&1 || rc=$?
  [ "$rc" != 0 ] || why=$(results_why "$out/out.txt")
  [ "$rc" != 2 ] || why=$(syntax_why "$t" "$out/out.txt")
  if [ "$rc" = 0 ] && [ -z "$why" ]; then echo "ok    $name"
  elif [ "$rc" = 2 ] && [ -z "$why" ]; then reason=$(skip_reason "$out/out.txt"); echo "SKIP  $name${reason:+  $reason}"
  else echo "FAIL  $name"; [ -z "$why" ] || echo "  $why"; awk 'p { print; p = /^ *FAIL /; next } /^ *FAIL / { print; p = 1 }' "$out/out.txt" | head -n 20; tail -n 20 "$out/out.txt"; fail=1; fi
}
# Sort only the shard's file list in a subshell: tests keep the caller's locale.
test_files() (
  [ -z "$shard" ] || export LC_ALL=C
  printf '%s\0' "$dir"/*.sh
)
for t in "$dir"/unit-*.sh; do run_one "$t"; done
i=0
while IFS= read -r -d '' t; do
  case ${t##*/} in unit-*|live.sh|cloud-live.sh) continue ;; esac
  [ -f "$t" ] || continue
  i=$((i + 1))
  if [ -n "$shard" ] && [ $(((i - 1) % sn + 1)) -ne "$sk" ]; then continue; fi
  run_one "$t"
done < <(test_files)
exit $fail
