# shellcheck shell=bash
# The search for sessions remote-session didn't start that run claude or codex, for list. Definitions only; it reads what
# host-2-codex.sh reads (codex_snapshot, codex_alive).
# hand_started_kind <session id>: claude or codex when one runs in any pane of the session (as the pane's own program or below its
# shell), by claude_name and codex_alive. 1: neither. 2: the process list couldn't be read, or neither was found while a pane
# was left out of it (codex_snapshot's 3, and codex_alive with a word)
hand_started_kind() {
  local owner snapshot pid stamp comm rc=0 part=0
  if ! { owner=$(tm display-message -p -t "$1" '#{pid}/#{session_id}/#{session_created}' 2>/dev/null) && codex_valid_owner "$owner"; }; then
    tm has-session -t "$1" 2>/dev/null || return 1; return 2
  fi
  snapshot=$(codex_snapshot "$owner" 3) || part=$?
  [ "$part" = 0 ] || [ "$part" = 3 ] || { tm has-session -t "$1" 2>/dev/null || return 1; return 2; }
  # a pane whose program ended (remain-on-exit) is in no process list: it runs neither. One left out may run either
  [ -n "$snapshot" ] || { [ "$part" = 0 ] || return 2; return 1; }
  # shellcheck disable=SC2034  # pid and stamp are read only to reach comm
  while IFS=$'\t' read -r pid stamp comm; do claude_name "$comm" && { echo claude; return 0; }; done <<<"$snapshot"
  CODEX_CREATED=$owner codex_alive partial || rc=$?
  case $rc in 0) echo codex ;; 1) [ "$part" = 0 ] || return 2; return 1 ;; *) return 2 ;; esac
}
# hand_started_lines <socket note> <rows>: a line `<tmux name> hand-started claude|codex<note>` for each row ("<session id>", a tab,
# the name) whose session runs one. The name's space, tab, | and control characters print as ?. Read only: it types nothing and
# writes nothing. A session whose processes can't be read gets a warning on stderr and no line; the exit code stays as it was
hand_started_lines() {
  local id name kind rc
  while IFS=$'\t' read -r id name; do
    [ -n "$id" ] || continue
    rc=0; kind=$(hand_started_kind "$id" </dev/null) || rc=$?
    name=${name//[[:space:][:cntrl:]|]/?}
    case $rc in
      0) printf '%s hand-started %s%s\n' "$name" "$kind" "${1:+ $1}" ;;
      2) echo "remote-session: $name: hand-started session's processes couldn't be read" >&2 ;;
    esac
  done <<<"$2"
  return 0
}
# hand_started_local: with no tmux-socket-also, the chosen server's sessions that list shows no other line for
hand_started_local() {
  # shellcheck disable=SC2034  # tm reads dflt
  local dflt="" id n rows=""
  while IFS=$'\t' read -r id n; do
    case $n in rs-*|"") continue ;; esac
    plain_ours "$n" || rows+="$id"$'\t'"$n"$'\n'
  done < <(tm list-sessions -F '#{session_id}'$'\t''#{session_name}' 2>/dev/null)
  hand_started_lines "" "$rows"
}
# hand_started_pass <server> <socket path> <rows>: one server of tmux-socket-also's scan. Those scanned: the
# chosen one and each one the file names. tmux's default server, which list also looks at (-) for our own older sessions, only
# when the file names it too (by any name with that socket path)
hand_started_pass() {
  local a named=""
  if [ "$1" = - ]; then
    for a in ${ALSO:-}; do [ "$(panes_of "$a" | awk -F'\t' 'NR == 1 { print $3 }')" != "$2" ] || named=1; done
    [ -n "$named" ] || return 0
  fi
  ( use_server "$1"; hand_started_lines "(${2##*/} socket)" "$3" ) || :
}
