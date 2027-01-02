#!/usr/bin/env bash
# Simpler-stop contract. Terminal, process and signal effects are mocked; no session is started.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
check() { local title=$1; shift; if ( "$@" ); then ok "$title"; else bad "$title"; fi; }
adapter() {
  . "$root/lib/host-2-codex.sh"
  STATE=$t/state HOME=$t/home RUNS=$t/home/runs RCF=$t/home/.config/remote-session S=rs-demo SOCK=chosen dflt=''
  mkdir -p "$STATE" "$RUNS/demo" "$RCF"
  owner='700/$3/1700' current='rs-demo|codex|700|$3|1700'
  fail() { echo "refused: $*" >&2; exit 5; }
  canon() { python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"; }; start_dir_ok() { :; }
  sleep() { :; }; ps() { return 1; }; kill() { echo "$*" >> "$t/signals"; }
  rm -f "$t/signals" "$t/ended" "$t/condition"
  codex_query() { [ ! -e "$t/ended" ] || return 1; printf '%s\n' "$current"; }
  tm() { case $1 in if-shell) echo "$*" > "$t/condition"; touch "$t/ended" ;; esac; }
}
creation() {
  adapter
  d=$RUNS/demo scrub='' MADE='' CODEX_CREATED=''
  cd_or_gone() { :; }
  tm() { [[ $* == *'set-option'*'@rs_cli codex'* ]] || return 1; echo '700/$3/1700'; }
  codex_create demo
  [ "$CODEX_CREATED" = "$owner" ] && [ "$MADE" = rs-demo ]
}
check 'creation returns session identity and sets the kind together' creation
early() {
  local kind=$1 can_end=$2 out
  out=$(bash -s -- "$root" "$t/early-$1-$2" "$kind" "$can_end" 2>&1 <<'SH'
root=$1 STATE=$2 kind=$3 can_end=$4
mkdir -p "$STATE"
. "$root/lib/host-2-codex.sh"
eval "$(sed -n '/^protected_dirs() {/,/^}/p;/^protected_hit() {/,/^}/p' "$root/lib/host-2-cloud.sh")"
eval "$(sed -n '/^start_left() {/,/^}/p' "$root/lib/host-1-helpers.sh")"
cmd=start cli=codex CODEX_NAME=demo CODEX_CREATED='' MADE='' S=rs-demo SLDONE='' TLOCK='' d=/demo scrub=''
cd_or_gone() { :; }; codex_snapshot() { :; }; sleep() { :; }
codex_query() { [ ! -e "$STATE/ended" ] || return 1; echo 'rs-demo||700|$3|1700'; }
tm() {
  case $1 in
    (new-*) echo '700/$3/1700'; [ "$kind" != mark ] ;;
    (if-shell) [ "$can_end" = 0 ] || touch "$STATE/ended" ;;
  esac
}
fail() { echo "failure: $*" >&2; start_left; exit 5; }
codex_create demo
fail "$kind"
SH
  ); rc=$?
  local want=none; [ "$can_end" = 1 ] || want=running
  [ "$rc" = 5 ] && [ "${out##*$'\n'}" = "remote-session: start-left: $want" ]
}
for kind in mark events launched; do
  for can_end in 1 0; do check "early $kind failure ends only its created session ($can_end)" early "$kind" "$can_end"; done
done

ending() {
  local why=$1
  adapter
  codex_snapshot() { printf '200\told\t/helper\n'; }
  codex_identity() { echo old; }
  out=$(codex_end demo "$owner" "$why" 2>&1); rc=$?
  local condition='#{==:#{pid}/#{session_id}/#{session_created},700/$3/1700}'
  [ "$why" != stop ] || condition='#{==:#{@rs_cli}/#{pid}/#{session_id}/#{session_created},codex/700/$3/1700}'
  grep -qF "$condition" "$t/condition" && [ "$rc" = 0 ] && [[ $out == *'still running after demo ended: 200 (helper)'* ]] && [ ! -e "$t/signals" ] &&
    grep -qF '700/$3/1700' "$t/condition"
}
check 'stop reports a surviving process without signalling it' ending stop
check 'failed start reports a survivor without signalling it' ending start
failed_start_files() {
  adapter
  touch "$STATE/demo.plain" "$STATE/demo.events"
  codex_snapshot() { :; }
  codex_end demo "$owner" start || return 1
  [ -e "$STATE/demo.plain" ] && [ -e "$STATE/demo.events" ]
}
check 'failed start retains plain and events files like Claude' failed_start_files

uncertain() {
  local expected_query_status=$1 snapshot_status=${2:-1}
  adapter
  codex_snapshot() { return "$snapshot_status"; }
  codex_query() { return "$expected_query_status"; }
  tm() { :; }
  out=$(codex_end demo "$owner" stop 2>&1); rc=$?
  if [ "$expected_query_status" = 1 ]; then [ "$rc" = 0 ] && [[ $out == *"couldn't check for processes left by demo"* ]]
  else [ "$rc" != 0 ] && [[ $out == *"couldn't end"* ]]; fi
}
check 'an unavailable snapshot is reported after an ended session' uncertain 1
check 'so is one a signal cut short' uncertain 1 143
check 'an unreadable post-kill identity is not reported as ended' uncertain 2
replacement() {
  local field=$1
  adapter
  case $field in session) current='rs-demo|codex|700|$4|1800' ;; server) current='rs-demo|codex|800|$3|1700' ;; esac
  codex_snapshot() { :; }
  tm() { echo "$*" > "$t/condition"; } # conditional mismatch: replacement stays alive
  codex_end demo "$owner" start || return 1
  [ ! -e "$t/ended" ] && [ ! -e "$t/signals" ]
}
check 'a replacement session is not the failed start identity' replacement session
check 'a restarted server cannot reuse the saved identity' replacement server
split_identity() {
  adapter
  codex_snapshot() { :; }; codex_identity() { return 1; }
  codex_end demo "$owner" start || return 1
  [ -e "$t/ended" ] && ! grep -q pane_pid "$t/condition"
}
check 'split or respawned panes do not change session ownership' split_identity
state_before_wait() {
  adapter
  for f in plain settings.json pending drop-enter draft rc status status.tmp last-screen startfail codex-exit; do touch "$STATE/demo.$f"; done
  touch "$STATE/demo.events"
  codex_snapshot() { printf '200\told\thelper\n'; }
  codex_identity() { echo old; }
  sleep() { [ ! -e "$STATE/demo.plain" ] && [ ! -e "$STATE/demo.last-screen" ] || touch "$t/late-cleanup"; touch "$STATE/demo.status"; }
  rm -f "$t/late-cleanup"
  codex_end demo "$owner" stop >/dev/null 2>&1 || return 1
  [ ! -e "$t/late-cleanup" ] && [ -e "$STATE/demo.status" ] && [ -e "$STATE/demo.events" ]
}
check 'state cleanup precedes the wait and never deletes successor state' state_before_wait
snapshot() {
  adapter
  tm() { printf '200\n300\n'; }
  ps() { echo "$*" > "$t/ps-args"; printf '%s\n' '1 0 Mon Jan  1 00:00:00 2024 /init' '200 1 Mon Jan  1 00:00:01 2024 /shell' '201 200 Mon Jan  1 00:00:02 2024 /codex' '300 1 Mon Jan  1 00:00:03 2024 /second' '301 300 Mon Jan  1 00:00:04 2024 /worker' '999 1 Mon Jan  1 00:00:05 2024 /unrelated'; }
  out=$(codex_snapshot "$owner") || return 1
  [ "$(cut -f1 <<<"$out" | sort -n | tr '\n' ' ')" = '200 201 300 301 ' ] && ! grep -q args "$t/ps-args"
}
check 'one reporting snapshot covers every pane and excludes siblings' snapshot
# panes <pid|dead|?>...: list-panes on tmux 3.8a. A dead pane has no pid, nor has one whose program runs on without its terminal (?).
panes() { local p; for p; do case $p in (dead|'?') [[ $asked == *'#{?pane_dead,dead,?}'* ]] || p='' ;; esac; printf '%s\n' "$p"; done; }
roots_adapter() { adapter; rm -f "$t/ps-calls"; ps() { echo x >> "$t/ps-calls"; printf '%s\n' '1 0 Mon Jan  1 00:00:00 2024 /init' '300 1 Mon Jan  1 00:00:03 2024 /second' '301 300 Mon Jan  1 00:00:04 2024 /worker'; }; }
dead_beside() {
  local first; roots_adapter
  for first in dead '?'; do
    tm() { asked=$*; panes "$first" 300; }
    out=$(codex_snapshot "$owner") && [ "$(cut -f1 <<<"$out" | sort -n | tr '\n' ' ')" = '300 301 ' ] || return 1
  done
}
check 'a pane with no pid, listed first, is not a root; the running pane beside it is' dead_beside
all_dead() { roots_adapter; tm() { asked=$*; panes dead dead; }; out=$(codex_snapshot "$owner") && [ -z "$out" ] && [ ! -e "$t/ps-calls" ]; }
check 'a session whose panes are all dead has an empty snapshot' all_dead
unreadable() {
  roots_adapter
  case $1 in
    list-panes) tm() { echo 300; return 1; } ;;
    nothing) tm() { :; } ;;
    running) tm() { asked=$*; panes dead '?'; } ;;
    ps) tm() { echo 300; }; ps() { return 1; } ;;
    awk) tm() { echo 300; }; awk() { return 2; } ;;
  esac
  ! codex_snapshot "$owner" >/dev/null
}
check 'a failing list-panes stays unreadable' unreadable list-panes
check 'list-panes that prints nothing and exits 0 stays unreadable' unreadable nothing
check 'a program running without its terminal, and no pane pid, stays unreadable' unreadable running
check 'a failing ps stays unreadable' unreadable ps
check 'a failing awk is unreadable too' unreadable awk
# end_with <pid|dead|?>...: stop's stderr and exit for a session with those panes, whose process 300 outlives it
end_with() {
  roots_adapter; local list=("$@")
  tm() { case $1 in list-panes) asked=$*; panes "${list[@]}" ;; if-shell) touch "$t/ended" ;; esac; }
  codex_identity() { [ "$1" != 300 ] || echo 'Mon Jan 1 00:00:03 2024'; }
  out=$(codex_end demo "$owner" stop 2>&1); rc=$?
}
survivor='remote-session: still running after demo ended: 300 (second)'
part_checked() {
  local order row; for order in '? 300' '300 ?' 'dead ? 300'; do
    read -ra row <<<"$order"; end_with "${row[@]}"
    [ "$rc" = 0 ] && [ "$out" = "remote-session: couldn't check every pane for processes left by demo"$'\n'"$survivor" ] || return 1
  done
}
check "stop says it couldn't check every pane, and still lists what the others left" part_checked
all_checked() { end_with dead 300; [ "$rc" = 0 ] && [ "$out" = "$survivor" ]; }
check 'a dead pane beside a running one is no pane stop could not check' all_checked
part_for_stop_only() { roots_adapter; tm() { asked=$*; panes '?' 300; }; CODEX_CREATED=$owner; [ "$(codex_processes | sort -n | tr '\n' ' ')" = '300 301 ' ] && codex_processes >/dev/null; }
check 'the other readers still get the panes that could be read' part_for_stop_only
report_contract() {
  adapter
  tm() { echo 10000; }; ps() { cat "$root/tests/fixtures-codex/ps-macos.snapshot"; }
  out=$(codex_snapshot "$owner") || return 1
  [ "$out" = $'10000\tMon Dec 7 15:34:20 2026\tps' ]
}
check 'real ps reporting contract reads pid start time and command without arguments' report_contract

gate() {
  local how=$1
  adapter
  cmd=idle NAME_RE='^[a-z0-9][a-z0-9-]{0,40}$'
  sess() { SOCK=default dflt=1 S=rs-demo; }
  [ "$how" != marked ] || cmd=clear
  case $how in missing) current='other|codex|700|$4|1800' ;; unmarked) current='rs-demo||700|$3|1700' ;; error) codex_query() { return 2; } ;; esac
  if [ "$how" = error ] || [ "$how" = marked ]; then
    out=$(codex_gate demo 2>&1); rc=$?
    [ "$rc" = 5 ] && [ ! -e "$t/signals" ] && { [ "$how" != marked ] || [[ $out == *"demo is a Codex session; clear doesn't support Codex yet"* ]]; }
  else codex_gate demo && [ "$SOCK/$dflt/$S" = chosen//rs-demo ]; fi
}
check 'the gate refuses unsupported commands on a marked session' gate marked
check 'kind read failure never falls through to Claude' gate error
check 'missing name cannot adopt the attached marked session' gate missing
check 'an unmarked lookup leaves session-routing variables untouched' gate unmarked
list_error() {
  adapter
  eval "$(sed -n '/^list_all() {/,/^}/p' "$root/lib/host-1-helpers.sh")"
  ALSO='' SOCK='' cmd=list
  sess() { S=rs-$1; }; tm() { echo rs-demo; }; codex_query() { return 2; }
  out=$(list_all 2>&1); rc=$?
  [ "$rc" = 5 ] && [[ $out == *"kind couldn't be read"* ]] && ! grep -qx 'demo ' <<<"$out"
}
check 'list propagates a failed kind read rather than printing an empty state' list_error

query_shutdown() {
  local message=$1 how=$2 expected calls out rc
  adapter
  . "$root/lib/host-2-codex.sh"
  rm -f "$t/queries" "$t/query-sleeps"
  sleep() { echo "$1" >> "$t/query-sleeps"; }
  tm() {
    local calls=0; [ ! -e "$t/queries" ] || calls=$(wc -l < "$t/queries" | tr -d " ")
    echo query >> "$t/queries"
    if [ "$how" = forever ] || [ "$calls" = 0 ]; then echo "$message" >&2; return 1; fi
    echo 'no server running' >&2; return 1
  }
  out=$(codex_query '=rs-demo:' 2>&1); rc=$?
  calls=$(wc -l < "$t/queries" | tr -d " ")
  case $how in
    once) [ "$rc" = 1 ] && [ "$calls" = 2 ] ;;
    forever) [ "$rc" = 2 ] && [ "$calls" = 21 ] && [ "$(wc -l < "$t/query-sleeps" | tr -d " ")" = 20 ] ;;
  esac || return 1
  if [ "$how" = forever ]; then
    sess() { S=rs-demo; }; cmd=idle NAME_RE='^[a-z0-9-]+$'
    out=$(codex_gate demo 2>&1); rc=$?
    [ "$rc" = 5 ] && [[ $out == *"kind couldn't be read"* ]]
  fi
}
for message in 'server exited unexpectedly' 'lost server'; do
  check "transient $message gets a definite missing-session answer" query_shutdown "$message" once
  check "persistent $message stays unreadable after a bounded retry" query_shutdown "$message" forever
done
query_other_error() {
  adapter
  . "$root/lib/host-2-codex.sh"
  rm -f "$t/queries"
  tm() { echo query >> "$t/queries"; echo 'permission denied' >&2; return 1; }
  out=$(codex_query '=rs-demo:' 2>&1); rc=$?
  [ "$rc" = 2 ] && [ "$(wc -l < "$t/queries" | tr -d " ")" = 1 ]
}
check 'a non-shutdown kind-read error is never retried' query_other_error
list_continues() {
  local which=$1 out rc
  adapter
  eval "$(sed -n '/^list_all() {/,/^}/p' "$root/lib/host-1-helpers.sh")"
  eval "$(sed -n '/^list_servers() {/,/^}/p' "$root/lib/host-1-helpers.sh")"
  ALSO='' SOCK='' cmd=list
  sess() { S=rs-$1; }; tm() { printf 'rs-broken\nrs-readable\n'; }
  state() { echo idle; }
  codex_query() { [ "$1" != '=rs-broken:' ] || return 2; echo 'rs-readable||700|$3|1700'; }
  if [ "$which" = plain ]; then
    tm() { :; }; touch "$STATE/broken.plain" "$STATE/readable.plain"; plain_ours() { return 0; }
  elif [ "$which" = default ]; then
    SOCK=chosen
    tm() { :; }; env() { printf 'rs-broken\nrs-readable\n'; }; on_default() { return 0; }
  elif [ "$which" = also ]; then
    ALSO=second
    servers() { echo first; }; use_server() { :; }
    panes_of() { printf 'rs-broken\t$1 1700\t/tmp/first\tx\nrs-readable\t$2 1700\t/tmp/first\tx\n'; }
  fi
  echo 'id https://example.invalid demo' > "$STATE/last.cloud"
  out=$(list_all 2>&1); rc=$?
  [ "$rc" = 5 ] && [[ $out == *"kind couldn't be read"* ]] &&
    grep -q '^readable idle' <<<"$out" && grep -q '^last cloud ' <<<"$out"
}
for which in normal plain default also; do check "list continues after a $which kind-read failure, then exits 5" list_continues "$which"; done
sess_refusal() {
  local actual expected actual_rc expected_rc
  adapter
  # find_server is byte-for-byte the base's function. Compare its normal refusal with the gated path.
  eval "$(sed -n '/^find_server() {/,/^}/p' "$root/lib/host-1-helpers.sh")"
  touch "$STATE/demo.events"
  servers() { printf 'first\nsecond\n'; }; on_server() { echo "/tmp/$1"; }
  sess() { find_server "$1"; }
  fail() { echo "remote-session: $*" >&2; exit 5; }
  cmd=idle NAME_RE='^[a-z0-9-]+$'
  expected=$( (sess demo) 2>&1); expected_rc=$?
  actual=$( (codex_gate demo; sess demo) 2>&1); actual_rc=$?
  [ "$actual_rc" = "$expected_rc" ] && [ "$actual_rc" = 5 ] && [ "$actual" = "$expected" ] &&
    [[ $actual == 'remote-session: demo runs on more than one tmux server (first and second)'* ]]
}
check 'a routing refusal matches the base refusal once, without a kind-read error' sess_refusal

folder() {
  local kind=$1
  adapter
  local target=$STATE
  [ "$kind" != outside ] || target=$t/outside
  mkdir -p "$target" "$RUNS/base/.claude"
  rm -f "$RUNS/base/.claude/worktrees"; ln -s "$target" "$RUNS/base/.claude/worktrees"
  d=$RUNS/base/.claude/worktrees/new adirs=''
  canon() { python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
  bounded() { :; }
  start_dir_ok() { [[ $1 == "$RUNS"/* ]] && [[ $1 != "$STATE"/* ]] || fail 'canonical folder refused'; }
  out=$(codex_check 2>&1); rc=$?
  [ "$rc" = 5 ] && [ ! -e "$target/new" ]
}
check 'workspace parent linked into state is refused before creation' folder state
check 'workspace parent linked outside allowed roots is refused before creation' folder outside
aliases() {
  adapter
  HOME=$t/alias-home RUNS=$t/alias-home/runs RCF=$t/alias-home/.config/remote-session STATE=$t/alias-home/.local/state/remote-session d=$t/alias-home/runs/demo
  mkdir -p "$d" "$HOME/.ssh/child" "$HOME/.SSH/child" "$HOME/.codex" "$HOME/.CODEX" "$RCF" "$HOME/.CONFIG/REMOTE-SESSION" "$STATE" "$HOME/.LOCAL/STATE/REMOTE-SESSION"
  bounded() { return 0; }; canon() { echo "$1"; }; fail() { echo "$*" >&2; exit 5; }
  # Linux does not supply a case-insensitive volume; emulate only -ef alias identity, leaving string checks real.
  [() { if builtin [ "${2:-}" = -ef ]; then builtin [ "$(printf %s "$1" | tr '[:upper:]' '[:lower:]')" = "$(printf %s "$3" | tr '[:upper:]' '[:lower:]')" ]; else builtin [ "$@"; fi; }
  for a in "$HOME/.SSH" "$HOME/.SSH/child" "$HOME/.CODEX" "$HOME/.CONFIG" "$HOME/.CONFIG/REMOTE-SESSION" "$HOME/.LOCAL/STATE/REMOTE-SESSION"; do
    adirs=$a
    ( codex_check ) >/dev/null 2>&1; rc=$?
    builtin [ "$rc" = 5 ] || return 1
  done
}
check 'H4 filesystem identity rejects protected alternate-case ancestry' aliases
canonical_newline() {
  local which=$1 out rc
  adapter
  bounded() { return 0; }
  canon() { python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
  local target=$RUNS/prefix$'\n'$HOME/.ssh
  mkdir -p "$target"; rm -f "$RUNS/alias"; ln -s "$target" "$RUNS/alias"
  d=$RUNS/demo adirs=$RUNS/alias
  if [ "$which" = start ]; then d=$(canon "$RUNS/alias"); adirs=""; fi
  out=$(codex_check 2>&1); rc=$?
  [ "$rc" = 5 ] && [[ $out == *control* ]]
}
check 'A canonical extra-folder target cannot inject a newline' canonical_newline extra
check 'A canonical start folder cannot hold a newline' canonical_newline start


trailing_newline() {
  local which=$1 out rc
  adapter
  bounded() { :; }
  local target=$RUNS/trailing$'\n'
  mkdir -p "$target" "$RUNS/trailing"
  rm -f "$RUNS/end-alias"; ln -s "$target" "$RUNS/end-alias"
  d=$RUNS/demo adirs=$RUNS/end-alias
  if [ "$which" = start ]; then d=$RUNS/end-alias; adirs=''; fi
  out=$(codex_check 2>&1); rc=$?
  [ "$rc" = 5 ] && [[ $out == *control* ]]
}
check 'canonical extra folder ending in newline is refused without trimming it' trailing_newline extra
check 'canonical start folder ending in newline is refused without trimming it' trailing_newline start
# A pane left out of the process list (tmux gives it no number: ?). partial <comm of process 300> <pane>...: the session's panes
partial() {
  roots_adapter; CODEX_CREATED=$owner; PARTS=("${@:2}"); COMM=$1
  . "$root/lib/host-2-hand.sh"
  eval "$(sed -n '/^claude_name()/p' "$root/lib/host-1-helpers.sh")"
  tm() { case $1 in list-panes) asked=$*; panes "${PARTS[@]}" ;; display-message) echo '700/$3/1700' ;; has-session) return 0 ;; esac; }
  ps() {
    case $1 in
      -p) [ "$2" != 400 ] || return 1; if [ "$4" = comm= ]; then echo "$COMM"; else echo "$COMM --x"; fi ;;
      *) printf '%s\n' '1 0 Mon Jan  1 00:00:00 2024 /init' "300 1 Mon Jan  1 00:00:03 2024 $COMM" '400 1 Mon Jan  1 00:00:05 2024 sh' ;;
    esac
  }
  pane() { :; }; codex_screen() { echo ready; }
}
idle_says() { out=$( (codex_idle) 2>&1 ); rc=$?; }
idle_unread() { partial sh '?' 300; idle_says; [ "$rc" = 5 ] && [[ $out == *"Codex processes couldn't be read"* ]]; }
check 'idle: a pane left out and no Codex in the rest is unreadable, not exited' idle_unread
# the first list is whole and holds 400, which is gone at its detail read; the reread leaves a pane out
idle_unread_reread() {
  partial sh 300 400
  tm() { case $1 in list-panes) asked=$*; if [ -e "$t/reread" ]; then panes '?' 300; else : > "$t/reread"; panes 300 400; fi ;; esac; }
  rm -f "$t/reread"; idle_says; [ "$rc" = 5 ] && [[ $out == *"Codex processes couldn't be read"* ]]
}
check 'idle: a pane left out at a reread is unreadable too' idle_unread_reread
idle_found() { partial codex '?' 300; idle_says; [ "$rc" = 0 ] && [ "$out" = idle ]; }
check 'idle: Codex found beside a left-out pane answers as ever' idle_found
# reread <comm of process 400, whose detail read fails> <comm of process 300>: 400 is first in the list; the reread leaves a pane
# out, which codex_processes says only when it is asked with a word
reread() {
  partial sh 300; rm -f "$t/reread"; FIRST=$1 SECOND=$2
  codex_processes() { if [ -e "$t/reread" ]; then echo 300; [ -z "${1:-}" ] || return 3; return 0; fi; : > "$t/reread"; printf '400\n300\n'; }
  ps() { if [ "$2" = 400 ]; then [ "$FIRST" = node ] && [ "$4" = comm= ] && { echo node; return; }; return 1; fi; echo "$SECOND"; }
  idle_says
}
reread_found() { reread "$1" codex; [ "$rc" = 0 ] && [ "$out" = idle ]; }
check 'idle: Codex found after a reread that left a pane out answers as ever' reread_found gone
check 'idle: the same after a node reread' reread_found node
reread_unread() { reread "$1" sh; [ "$rc" = 5 ] && [[ $out == *"Codex processes couldn't be read"* ]]; }
check 'idle: no Codex after a reread that left a pane out is unreadable' reread_unread gone
check 'idle: the same after a node reread' reread_unread node
failed_list() {
  partial sh 300; tm() { return 1; }
  out=$(codex_processes partial); rc=$?; [ "$rc" = 1 ] && [ -z "$out" ] || return 1
  codex_alive partial; [ "$?" = 2 ]
}
check 'a failed list with the word is a failed list, not a partial one' failed_list
empty_rest() { partial sh '?' 999; out=$(codex_processes partial); rc=$?; [ "$rc" = 1 ] && [ -z "$out" ]; }
check 'a partial list with an empty rest stays a failed list' empty_rest
# send's own loop after the paste, list and start's wait ask with no word: not found stays not found
no_word() { partial sh '?' 300; codex_alive; [ "$?" = 1 ]; }
check 'with no word, a left-out pane and no Codex is still not found' no_word
tools_unread() {
  partial sh '?' 300; CODEX_TOOL_SERVERS='[]'
  out=$(codex_tools_process_check); rc=$?; [ "$rc" = 1 ] && [ "$out" = 'tool process tree could not be read' ]
}
check '--no-tools: a pane left out fails the check' tools_unread
hand_says() { out=$(hand_started_kind demo 2>&1); rc=$?; }
hand_unread() { partial sh '?' 300; hand_says; [ "$rc" = 2 ] && [ -z "$out" ]; }
check 'hand-started: a pane left out and neither found is unreadable' hand_unread
hand_empty_rest() { partial sh '?' 999; hand_says; [ "$rc" = 2 ] && [ -z "$out" ]; }
check 'hand-started: a pane left out and an empty rest is unreadable' hand_empty_rest
hand_first_look() {
  partial sh 300
  tm() { case $1 in list-panes) asked=$*; if [ -e "$t/first" ]; then panes 300; else : > "$t/first"; panes '?' 300; fi ;; display-message) echo '700/$3/1700' ;; has-session) return 0 ;; esac; }
  rm -f "$t/first"; hand_says; [ "$rc" = 2 ]
}
check 'hand-started: a pane left out of the first list only is still unreadable' hand_first_look
hand_later_look() {
  partial sh 300
  tm() { case $1 in list-panes) asked=$*; if [ -e "$t/first" ]; then panes '?' 300; else : > "$t/first"; panes 300; fi ;; display-message) echo '700/$3/1700' ;; has-session) return 0 ;; esac; }
  rm -f "$t/first"; hand_says; [ "$rc" = 2 ]
}
check 'hand-started: a pane left out of a later list is unreadable' hand_later_look
hand_claude() { partial 2.1.300 '?' 300; hand_says; [ "$rc" = 0 ] && [ "$out" = claude ]; }
check 'hand-started: claude found beside a left-out pane stands' hand_claude
hand_codex() { partial codex '?' 300; hand_says; [ "$rc" = 0 ] && [ "$out" = codex ]; }
check 'hand-started: Codex found beside a left-out pane stands' hand_codex
# guards: these answer as before
list_word() { partial sh '?' 300; out=$(codex_list_state demo); [ "$out" = exited ]; }
check "list still says exited with a pane left out and no Codex in the rest" list_word
start_wait() {
  partial codex '?' 300; STATE=$t/state swait=30 callhost=local
  ps() { case $1 in -p) if [ -e "$t/gone" ]; then echo sh; else echo codex; fi ;; *) printf '%s\n' '300 1 Mon Jan  1 00:00:03 2024 codex' ;; esac; }
  codex_screen() { : > "$t/gone"; echo unknown; }
  rm -f "$t/gone"; out=$( (codex_wait demo) 2>&1 ); rc=$?; [ "$rc" = 5 ] && [[ $out == *'codex exited'* ]]
}
check "start's wait still says codex exited with a pane left out" start_wait
# send_with <comm>: send a message, with everything past the readiness read stubbed
send_with() {
  partial "$1" '?' 300; rm -f "$t/typed"
  bang_first() { return 1; }; type_lock() { :; }; busy_typing() { exit 1; }
  codex_frame() { CODEX_FRAME=x CODEX_SIZE=1; }; codex_screen() { if [ "${1:-}" = --composer ]; then :; else echo ready; fi; }
  codex_type() { : > "$t/typed"; }
  out=$( (codex_send demo hello) 2>&1 ); rc=$?
}
send_unread() { send_with sh; [ "$rc" = 5 ] && [ ! -e "$t/typed" ]; }
check 'send types nothing and exits 5 with a pane left out and no Codex in the rest' send_unread
send_found() { send_with codex; [ "$rc" = 0 ] && [ -e "$t/typed" ]; }
check 'send types when Codex is found beside a left-out pane' send_found
# Source guard is deliberately independent of runtime mocks: all process signal commands, even signal zero, are forbidden.
python3 - "$root" <<'PY'
from pathlib import Path
import re,shlex,sys
root=Path(sys.argv[1]); text=(root/'lib/host-2-codex.sh').read_text()
def signals(s):
    lex=shlex.shlex(s,posix=True);lex.whitespace_split=True;lex.commenters='#'
    return [x for x in lex if re.search(r'(^|[;&|()\s])(?:[^\s]*/)?(?:kill|pkill|killall)(?=\s|$)', x)]
if signals(text): raise SystemExit('FAIL no-signal guard: Codex adapter contains a process signal command')
for planted in ('kill -0 200','pkill codex','killall codex','/bin/kill -0 200',"bash -c 'kill -TERM 200'"):
    if not signals(text+'\n'+planted): raise SystemExit('FAIL signal guard missed planted command')
sl=(root/'lib/host-1-helpers.sh').read_text().split('start_left() {',1)[1].split('\n}',1)[0]
branch=sl.split('elif',1)[0]
if 'codex_end' not in branch or 'tm kill-session' in branch or signals(branch):
    raise SystemExit('FAIL Codex start_left must end only through codex_end')
print('ok no-signal source guard, including planted signal commands')
PY
[ "$?" = 0 ] && ok 'Done 8 no process signal is reachable from Codex cleanup' || bad 'Done 8 no-signal source guard'
rs_summary
