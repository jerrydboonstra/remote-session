#!/usr/bin/env bash
# unit-protected-list.sh: the three folder checks (start_dir_why, runs_folder, codex_check) read one list of protected folders,
# refuse when it can't be read, and name none of those folders themselves. A throwaway HOME; runs offline.
# Usage: tests/unit-protected-list.sh
# The stubs and variables here are read by the functions loaded from lib/, and the planted line is text
# shellcheck disable=SC2016,SC2034,SC2154,SC2329
set -uo pipefail
# shellcheck source=/dev/null
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
cloud=$root/lib/host-2-cloud.sh helpers=$root/lib/host-1-helpers.sh codex=$root/lib/host-2-codex.sh
fn() { awk -v n="$1" 'index($0, n "() {") == 1 { print; if (/}[ \t]*$/) exit; p = 1; next } p { print } p && /^}/ { exit }' "$2"; }
HOME=$t/home; mkdir -p "$HOME/extra" "$HOME/.ssh" "$HOME/.codex" "$HOME/.config/remote-session"
HOME=$(cd "$HOME" && pwd -P); RUNS=$HOME/runs RCF=$HOME/.config/remote-session STATE=$HOME/.local/state/remote-session
unset REMOTE_SESSION_RUNS
printf '%s\n' "$HOME/extra" > "$RCF/runs"

echo "== no check names a protected folder of its own"
# own <text>: the text writes one of the listed folders. The runs file's own path, $RCF/runs, is not one
own() { sed -e 's/^[[:space:]]*#.*//' -e 's|\$RCF/runs||g' <<<"$1" | grep -qE '\.ssh|\.codex|RCF'; }
for spec in "start_dir_why $cloud" "runs_folder $helpers" "codex_check $codex"; do
  name=${spec%% *} body=$(fn "${spec%% *}" "${spec#* }")
  if [ -n "$body" ] && ! own "$body"; then ok "$name names none"; else bad "$name names a protected folder, or wasn't found"; fi
  # shellcheck disable=SC2016  # the planted line is text, not to be expanded here
  if own "$body"$'\n  x=$HOME/.ssh'; then ok "$name: one put back is seen"; else bad "$name: the guard sees nothing"; fi
done

echo "== each check refuses when the list can't be read"
# (d and adirs are read by codex_check)
# check <start|runs|adddir> <missing|empty|short|whole>: prints what the check says; status 0 means it let the folder through
# shellcheck disable=SC2034
check() (
  # shellcheck source=/dev/null
  . "$codex"
  eval "$(fn canon "$helpers")"; eval "$(fn start_dir_why "$cloud")"; eval "$(fn runs_folder "$helpers")"
  fail() { echo "$*"; exit 5; }
  if [ "$2" != missing ]; then eval "$(fn protected_dirs "$cloud")"; eval "$(fn protected_hit "$cloud")"; fi
  [ "$2" != empty ] || protected_dirs() { :; }
  [ "$2" != short ] || canon() { case $1 in */.ssh) return 1 ;; *) printf '%s\n' "$1" ;; esac; }
  case $1 in
    start) start_dir_why "$HOME/extra" || exit 5 ;;
    runs) runs_folder ;;
    adddir) codex_start_dir() { :; }; bounded() { :; }; d=$HOME/extra adirs=$HOME/extra; codex_check ;;
  esac
)
for c in start runs adddir; do
  if out=$(check "$c" whole 2>&1); then ok "$c: with the list, an ordinary folder passes"; else bad "$c whole: $out"; fi
  for how in missing empty short; do
    out=$(check "$c" "$how" 2>&1); rc=$?
    if [ "$rc" = 5 ]; then ok "$c: a $how list refuses"; else bad "$c, $how list: exit $rc: $out"; fi
  done
done
rs_summary
