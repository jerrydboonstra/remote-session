#!/usr/bin/env bash
# Contract tests of the Codex composer/menu fields we read, from real current captures. No tmux runs.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
[ -f "$root/lib/host-2-codex.sh" ] || { bad 'Codex screen reader is absent'; printf '%s\n' '› 1. Yes, proceed' '  2. No: command prints demo · /tmp/example' '  Press enter to confirm or esc to cancel' > "$t/approval-quoted"
check "$t/approval-quoted" approval
printf '%s\n' 'Update available · 1 to 2' '› 1. Update now' '  2. Later demo · /tmp/example' '  enter continue · esc skip' > "$t/update-quoted"
check "$t/update-quoted" update
rs_summary; exit 1; }
. "$root/lib/host-2-codex.sh"
echo '== native and npm Codex identity, without mistaking another node process for Codex'
codex_processes() { echo 100; }
ps() { case $* in *comm=*) echo "$mock_comm" ;; *args=*) echo "$mock_args" ;; esac; }
mock_comm=/opt/codex mock_args=""
codex_alive && ok 'native Codex recognized' || bad 'native Codex not recognized'
mock_comm=node mock_args='node /opt/vendor/@openai/codex/bin/codex.js'
codex_alive && ok 'npm Codex recognized' || bad 'npm Codex not recognized'
mock_args='node /opt/server.js'
codex_alive && bad 'unrelated node accepted' || ok 'unrelated node rejected'
echo '== missing Codex is refused before touching tmux'
bounded() { return 1; }
tm() { echo touched >> "$t/tmux-read"; }
fail() { printf 'refused: %s\n' "$*"; exit 5; }
canon() { echo "$1"; }; start_dir_ok() { :; }
d=/home/demo/project
got=$(codex_check demo 2>&1); rc=$?
[ "$rc" = 5 ] && [[ $got == *"codex missing from the login shell's PATH"* ]] && [ ! -e "$t/tmux-read" ] \
  && ok 'missing Codex fails before the pane' || bad "missing Codex: $rc: $got"
check() { local got; got=$(codex_screen < "$1"); [ "$got" = "$2" ] && ok "${1##*/}: $2" || bad "$1: expected $2, got $got"; }
for ver in 0.169.0 0.174.0; do
  for f in "$root/tests/fixtures-codex/$ver/"*.screen; do
    case ${f##*/} in
      ready-*|done-*) want=ready ;; busy-*) want=busy ;; unsent-*) want=typed ;;
      approval-*) want=approval ;; hooks-*) want=hooks ;; login-*) want=login ;; trust-*) want=trust ;;
    esac
    check "$f" "$want"
  done
done
check "$root/tests/fixtures-codex/update-0.160.0.screen" update
# Hand-made: wrapped status and a composer quoting all misleading markers, on a normal screen.
printf '%s\n' '› 1. Yes, proceed' '  Worked for 5s' '  esc to interrupt' '  Ask Codex to do anything' \
  '  Press enter to confirm or esc to cancel' '  GPT-6-Luna low' '  · ~/demo/project' > "$t/wrapped"
check "$t/wrapped" typed
printf '%s\n' '› Ask Codex to do anything' 'not a Codex status' > "$t/unknown"
check "$t/unknown" unknown
printf '%s\n' 'Hooks need review' '  3. Trust everything' '  enter confirm · esc skip' > "$t/unsafe-hooks"
check "$t/unsafe-hooks" unknown
rs_summary
