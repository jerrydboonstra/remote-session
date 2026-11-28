#!/usr/bin/env bash
# unit-status-guards.sh: two things stay in one place in the host files. (1) Only status_state reads a session's status file:
# any other line that names a .status file may only remove it or name it for the launch line. (2) The interactive claude
# command line is assembled only in launch_flags, so a flag is added in one place. preflight's `claude -p` probe and cloud's
# start are the two listed exceptions. Each check is tried on a planted fixture first. Reads text only: no tmux, ssh or claude.
# Usage: tests/unit-status-guards.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir

# outside <function> <file>...: the files' lines, as <file>:<line>:<text>, but comments and the named function's body
outside() {
  local fn=$1; shift
  awk -v fn="$fn" '
    FNR == 1 { in_fn = 0 }
    { t = $0; sub(/^[ \t]+/, "", t) }
    !in_fn && index(t, fn "() {") == 1 { in_fn = 1; ind = length($0) - length(t); if (t ~ /}[ \t]*$/ && t !~ /{[ \t]*$/) in_fn = 0; next }
    in_fn { if (length($0) - length(t) == ind && t ~ /^}/) in_fn = 0; next }
    t ~ /^#/ { next }
    { print FILENAME ":" FNR ":" $0 }' "$@"
}
status_reads() { outside status_state "$@" | grep -E '\.status([^A-Za-z_]|$)' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(rm -f |stf=)' || true; }
# an interactive launch: claude followed by a flag variable or one of the session flags
launches() { outside launch_flags "$@" | grep -E 'claude(\$[A-Za-z_{]| --permission-mode| --settings| --plugin-dir| --resume| --model)' | grep -vE ' -p | --cloud |fail "' || true; }

echo "== the checks find a planted second reader and a planted second launch line"
printf '%s\n' 'status_state() {' '  f=${EV%.events}.status' '}' 'other() { cat "${EV%.events}.status"; }' > "$t/reader.sh"
got=$(status_reads "$t/reader.sh")
[ "$(grep -c . <<<"$got")" = 1 ] && grep -q ':4:' <<<"$got" && ok "a second reader is named, status_state's own line is not" || bad "planted reader: '$got'"
printf '%s\n' '  launch_flags() {' '    launch="claude$mflag --permission-mode $m"' '  }' '  launch="RS_EVENTS=x claude$mflag --permission-mode $m"' > "$t/launch.sh"
got=$(launches "$t/launch.sh")
[ "$(grep -c . <<<"$got")" = 1 ] && grep -q ':4:' <<<"$got" && ok "a second launch line is named, launch_flags' own is not" || bad "planted launch: '$got'"

echo "== lib/"
grep -qE '^[[:space:]]*status_state\(\) \{' "$ROOT"/lib/host-*.sh && ok "status_state is there" || bad "no status_state in lib/host-*.sh"
got=$(status_reads "$ROOT"/lib/host-*.sh)
[ -z "$got" ] && ok "only status_state reads a status file" || bad "another reader: $got"
grep -qE '^[[:space:]]*launch_flags\(\) \{' "$ROOT"/lib/host-*.sh && ok "launch_flags is there" || bad "no launch_flags in lib/host-*.sh"
got=$(launches "$ROOT"/lib/host-*.sh)
[ -z "$got" ] && ok "the interactive claude line is built only in launch_flags" || bad "built elsewhere: $got"

rs_summary
