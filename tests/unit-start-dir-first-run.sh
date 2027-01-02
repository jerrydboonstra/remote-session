#!/usr/bin/env bash
# shellcheck disable=SC1091,SC2015,SC2154  # the sourced helpers are not followed (so t looks unset); `&& ok || bad` is this folder's idiom
# unit-start-dir-first-run.sh: on a disk that ignores letter case, start_dir_ok refuses the state folder in any spelling, on a
# machine's first use too, when nothing under ~/.local exists yet. It calls the real start_dir_ok, start_dir_why,
# codex_start_dir and codex_related, each case with its own HOME under a temporary folder. On a disk that tells cases apart,
# `[` is replaced so that -ef alone ignores case; where the disk ignores case the real `[` is used. The first line of output
# says which. Starts no tmux, ssh or claude. Usage: tests/unit-start-dir-first-run.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir

mkdir "$t/CaseProbe"
if [ -d "$t/caseprobe" ]; then
  stand_in=""; echo "disk: ignores letter case; the real [ is used"
else
  stand_in=1; echo "disk: tells cases apart; a stand-in [ ignores case for -ef only"
fi

# the one-line or many-line function <name> of a host file, as written there
fn() { awk -v n="$1" 'index($0, n "() {") == 1 { print; if (/}[ \t]*$/) exit; p = 1; next } p { print } p && /^}/ { exit }' "$2"; }
. "$root/lib/host-2-codex.sh"
eval "$(fn canon "$root/lib/host-1-helpers.sh")"
eval "$(fn start_dir_ok "$root/lib/host-1-helpers.sh")"
eval "$(fn start_dir_why "$root/lib/host-2-cloud.sh")"
eval "$(fn protected_dirs "$root/lib/host-2-cloud.sh")"
eval "$(fn protected_hit "$root/lib/host-2-cloud.sh")"
fail() { echo "remote-session: $*" >&2; exit 5; }

if [ -n "$stand_in" ]; then
  # ci_dir <absolute path>: a real folder has this path, compared without case
  ci_dir() {
    local rest=${1#/} cur="" part e hit
    shopt -s nocasematch
    while [[ -n $rest ]]; do
      part=${rest%%/*}; hit=""
      if [[ $rest == */* ]]; then rest=${rest#*/}; else rest=""; fi
      for e in "$cur"/* "$cur"/.*; do
        if [[ ${e##*/} == "$part" ]]; then hit=$e; break; fi
      done
      if [[ -z $hit ]]; then shopt -u nocasematch; return 1; fi
      cur=$hit
    done
    shopt -u nocasematch
    [[ -d $cur/ ]]
  }
  same_name() { local rc=1; shopt -s nocasematch; [[ $1 == "$2" ]] && rc=0; shopt -u nocasematch; return "$rc"; }
  # ci_test <the arguments of [ >: -ef ignores case, every other test is the real one
  ci_test() {
    if builtin [ "${2:-}" = -ef ]; then
      builtin [ "$1" -ef "$3" ] || { same_name "$1" "$3" && ci_dir "$1" && ci_dir "$3"; }
    else
      builtin [ "$@"
    fi
  }
  # through eval: ShellCheck can't parse a function named [
  eval '[() { ci_test "$@"; }'
fi

# home <name>: a fresh account with nothing under ~/.local
# shellcheck disable=SC2034  # RCF is read by the functions loaded above
home() {
  HOME=$t/$1; RUNS=$HOME/runs; RCF=$HOME/.config/remote-session; STATE=$HOME/.local/state/remote-session
  mkdir -p "$RUNS"
}
# start <claude|codex> <folder>: the folder check that start makes
start() {
  if [ "$1" = codex ]; then d=$2; codex_start_dir; else start_dir_ok "$2"; fi
}
# refused <home> <claude|codex> <folder below home> <reason> <label>
refused() {
  local out rc
  out=$( (home "$1"; start "$2" "$HOME/$3") 2>&1 ); rc=$?
  [ "$rc" = 5 ] && [[ $out == *"$4"* ]] && ok "$5" || bad "$5: exit $rc: $out"
}
allowed() {
  local out rc
  out=$( (home "$1"; start "$2" "$HOME/$3") 2>&1 ); rc=$?
  [ "$rc" = 0 ] && ok "$4" || bad "$4: exit $rc: $out"
}

if [ -n "$stand_in" ]; then
  echo "== the stand-in"
  mkdir -p "$t/si/Real"
  [ "$t/si/Real" -ef "$t/si/real" ] && [ "$t/si/real" -ef "$t/si/Real" ] && ok "a folder matches its other spelling, either way round" || bad "no match for an existing folder"
  ! [ "$t/si/gone" -ef "$t/si/GONE" ] && ok "two spellings of a missing folder don't match" || bad "missing folders matched"
  ! [ "$t/si/Real" -ef "$t/si/gone" ] && ! [ "$t/si/gone" -ef "$t/si/Real" ] && ok "a missing side doesn't match" || bad "a missing side matched"
fi

records="holds remote-session's own records"
for cli in claude codex; do
  echo "== first use, $cli"
  refused "$cli-state" "$cli" .LOCAL/State/Remote-Session "$records" "$cli: the state folder in other capitals is refused"
  refused "$cli-above" "$cli" .LOCAL "$records" "$cli: a folder above it in other capitals is refused"
  refused "$cli-below" "$cli" .Local/STATE/remote-session/x "$records" "$cli: a folder below it in other capitals is refused"
  mkdir -p "$t/$cli-nomake"; : > "$t/$cli-nomake/.local"
  refused "$cli-nomake" "$cli" proj "couldn't make $t/$cli-nomake/.local/state/remote-session" "$cli: a state folder that can't be made fails the start"
done

echo "== with the folder there"
mkdir -p "$t/kept/.local/state/remote-session"
for cli in claude codex; do
  refused kept "$cli" .local/state/remote-session "$records" "$cli: the state folder is refused"
  refused kept "$cli" .local "$records" "$cli: a folder above it is refused"
  refused kept "$cli" .local/state/remote-session/x "$records" "$cli: a folder below it is refused"
  refused kept "$cli" "" "is the home folder" "$cli: the home folder is refused"
  allowed kept "$cli" proj "$cli: another folder starts"
done

if [ -n "$stand_in" ]; then
  unset -f '['
  mkdir -p "$t/apart/.local/state/remote-session" "$t/apart/.LOCAL/state/remote-session"
  allowed apart claude .LOCAL/state/remote-session "a folder that differs only by case still starts, on a disk that tells them apart"
else
  echo "  skip  a folder that differs only by case: this disk ignores case"
fi

rs_summary
