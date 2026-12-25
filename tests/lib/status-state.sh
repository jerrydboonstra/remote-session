# status-state.sh: runs the host's own state() on a screen, an events journal and a status file, for unit-status-reader.sh and
# unit-state-parity.sh:  . "$(dirname "$0")/lib/status-state.sh"  (after lib/common.sh and rs_tmpdir; ROOT is the plugin's folder).
# The host's function files are sourced as they are, in a fresh bash. tmux, ps, the screen and sleep are shell functions, so no
# tmux server, process or claude is used: the pane's shell is pid 100 and the claude under it pid 200.
#   rs_status <file> <state> [key=value]...   a whole snapshot, as the mod writes one; any key may be replaced
#   rs_state <screen>                         prints "<word> <source> <age>" for $t/x.events (absent: no journal) and $t/x.status
#     ($RS_SOURCE: REMOTE_SESSION_STATE_SOURCE for the call; RS_PANE=missing|exited: no session, or no claude under the pane)
#   RS_IDLE=1 rs_state <screen>               prints what `idle` says (idle_check's word) instead
#   rs_turn_reads                             how many times the last rs_state read the pane for a finished-turn line

rs_status() {
  # bash 3.2 has no associative arrays: the defaults are key=value lines in the file's order, and an override key=value
  # replaces its key's value (the last one given wins); an override for a key not listed is ignored, as before
  local f=$1 st=$2 now kv o; shift 2; now=$(date +%s)
  while IFS= read -r kv; do
    for o in "$@"; do [ "${o%%=*}" != "${kv%%=*}" ] || kv=$o; done
    printf '%s\n' "$kv"
  done > "$f" <<DEFAULTS
state=$st
turn=t1
since=$now
progress=$now
tool=
open_tools=0
aborted=
session_id=s1
pid=200
version=2.1.332
model=m
gen=1
started=$((now - 100))
written=$now
prompts=1
reason=
permission_source=
seq=7
end=7
DEFAULTS
}

rs_state() {
  rm -f "$t/reads" "$t/sleeps"
  RS_ROOT_DIR=$ROOT RS_T=$t RS_SCREEN=$1 REMOTE_SESSION_STATE_SOURCE=${RS_SOURCE:-auto} RS_PANE=${RS_PANE:-} RS_IDLE=${RS_IDLE:-} TZ=UTC bash -s <<'EOF'
set -- "" idle
# a file, not . <(...): bash 3.2 sources nothing from a process substitution
cat "$RS_ROOT_DIR"/lib/host-[012]-*.sh > "$RS_T/host-012.sh"; . "$RS_T/host-012.sh"
S=rs-x EV=$RS_T/x.events
pane() { cat "$RS_SCREEN"; }
tm() { case $1 in
  has-session) [ "$RS_PANE" != missing ] ;;
  display) case "$*" in *pane_pid*) echo 100 ;; *) if [ "$RS_PANE" = exited ]; then echo bash; else echo claude; fi ;; esac ;;
  capture-pane) cat "$RS_SCREEN" ;;
esac; }
ps() { case "$*" in
  "-o ppid= -p 200") echo 100 ;; "-o ppid= -p 100") echo 1 ;; "-o ppid= -p 999") echo 1 ;;
  "-o comm= -p 200") echo claude ;; "-o comm= -p 999") echo claude ;; "-o comm= -p 100"*) echo bash ;;
  "-p 100 -o comm=") echo bash ;;
  -A*) echo "100 1 bash" ;;
  *) return 1 ;;
esac; }
sleep() { echo "$1" >> "$RS_T/sleeps"; }
eval "orig_$(declare -f turn_ended)"
turn_ended() { echo read >> "$RS_T/reads"; orig_turn_ended "$@"; }
# a plugin without the status reader (the base) answers with state() alone, so the rows that guard today's words still run there
if [ -n "${RS_IDLE:-}" ]; then idle_check x; echo "$st"; exit; fi
if declare -F state_why >/dev/null; then state_why; else echo "$(state) - -"; fi
EOF
}

rs_turn_reads() { if [ -f "$t/reads" ]; then grep -c . "$t/reads"; else echo 0; fi; }

# rs_screens: the screens both tests use, made in $t; the dialog ones are the captures in fixtures-dialog/
rs_screens() {
  local B; B=$(printf '─%.0s' $(seq 1 40))
  printf '❯ do it\n  ✻ Worked for 2s · done 11:59 PM\n\n%s\n❯ \n%s\n  ⏸ manual mode on\n' "$B" "$B" > "$t/done.screen"
  printf '❯ do it\n⏺ Bash(sleep 60)\n  ⎿  Running…\n\n%s\n❯ \n%s\n  esc to interrupt\n' "$B" "$B" > "$t/busy.screen"
  printf '❯ do it\n  ⎿  Claude usage limit reached. Your limit will reset at 5pm.\n\n%s\n❯ \n%s\n  ? for shortcuts\n' "$B" "$B" > "$t/limit.screen"
  cp "$ROOT/tests/fixtures-dialog/permission.screen" "$ROOT/tests/fixtures-dialog/help.screen" "$ROOT/tests/fixtures-dialog/askuserquestion.screen" "$t/"
}
