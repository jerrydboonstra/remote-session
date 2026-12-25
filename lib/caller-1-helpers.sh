# caller-1-helpers.sh: the caller side of remote-session, part 1: namecheck, remote(), save_draft(), text_arg and here_first(). Sourced by bin/remote-session (never run alone),
# after it has read the host files into REMOTE; remote() sends that body.
# NAME_RE: the one definition of a valid session name. namecheck <label> <value> <exit code> refuses any other value, on this side
# and on the host, where remote() sends both after its set -- line, ahead of the script. A host:name value gets the fix named.
NAME_RE='^[a-z0-9][a-z0-9-]{0,40}$'
namecheck() {
  [[ $2 =~ $NAME_RE ]] && return 0
  local v=$2 rest=""
  [[ $v =~ ^[^:]+:(.+)$ ]] && rest=${BASH_REMATCH[1]}
  if [ "$1" = name ] && [ -n "$rest" ] && [[ $rest =~ $NAME_RE ]]; then
    echo "remote-session: name is the session name, not host:name: give '$rest'" >&2
  elif [ "$1" = name ]; then
    echo "remote-session: name is a lowercase slug: '$v' (the session name start was given, or its --tmux-name)" >&2
  else
    echo "remote-session: $1 is a lowercase slug: '$v'" >&2
  fi
  exit "$3"
}

# remote <args...>: run REMOTE on the host with these arguments, quoted for its shell
# ssh's own failures (255) become 5, so no caller mistakes them for a session state
# The arguments ride on stdin, in a `set --` line ahead of the script, never in a command line: Linux caps one
# argument at 128 KB (MAX_ARG_STRLEN), and a long prompt is an argument. Local mode takes the same path.
# remote_run <body>: the host's half, over ssh or (local mode) in a bash here. Under start, inside remote()'s filter, it writes its
# exit code to $sl.rc, since the pipeline's own status is the filter's
remote_run() {
  local r=0
  if [ "$HOST" = local ]; then "$BASH" -s <<<"$1" || r=$?
  # keepalives end a link that dies mid-command (ssh exits 255 once 4 go unanswered, about 75s); they never cap a live wait
  else ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "$HOST" "bash -s" <<<"$1" || r=$?; fi
  [ -z "${sl:-}" ] || echo "$r" > "$sl.rc"
  return "$r"
}
remote() {
  local rc=0 body v
  body="set -- $(printf '%q ' "$SOCK" "$@")"$'\n'"NAME_RE='$NAME_RE'"$'\n'"ALSO=$(printf %q "$ALSO")"$'\n'"$(declare -f namecheck)"$'\n'"$REMOTE"
  # start's outcome contract: the host prints its start-left line when it fails. Its stderr goes through a filter that holds that
  # line back and keeps its value, so the line the caller prints at exit (start_left_exit, in the entry) is the only one, and
  # last, whatever ssh does after it. Until the host has said, what it left is unknown
  if [ "${cmd:-}" = start ]; then
    local sl; sl=$(mktemp "${TMPDIR:-/tmp}/rs-start-left.XXXXXX"); SLEFT=unknown
    { remote_run "$body" 2>&1 1>&3 3>&- | awk -v f="$sl" '/^remote-session: start-left: [a-z]+$/ { print $3 > f; close(f); next } { print; fflush() }' >&2; } 3>&1 || true
    rc=$(cat "$sl.rc" 2>/dev/null || echo 255); v=$(cat "$sl" 2>/dev/null || true); rm -f "$sl" "$sl.rc"
    [ -z "$v" ] || SLEFT=$v
  else remote_run "$body" || rc=$?
  fi
  [ "$rc" = 255 ] && [ "$HOST" != local ] && { echo "remote-session: ssh to $HOST failed" >&2; rc=5; }
  return "$rc"
}
# save_draft <file>: decodes the base64 on stdin into a new file, mode 600, never one that is there (exit 3). A write that fails
# leaves no part file. The bytes come on stdin, not as an argument, so no process list shows them
save_draft() {
  ( umask 077; python3 -I -c '
import base64, os, sys
data = base64.b64decode(sys.stdin.buffer.read().strip(), validate=True)
try:
    fd = os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
except FileExistsError:
    sys.exit(3)
try:
    with os.fdopen(fd, "wb") as f:
        f.write(data)
except OSError:
    os.unlink(sys.argv[1])
    sys.exit(4)
' "$1" 2>/dev/null )
}
text_arg() { if [ "${1:-}" = - ]; then cat; else printf '%s' "${1:-}"; fi; }
# bang_first <text>: the first visible character is ! after whitespace, controls and the listed Unicode marks.
# Read bytes under C so locale cannot change the check. Keep this list in step with its twin in lib/host-2-screen.sh.
# Each mark is compared with the first 3 bytes, not stripped with ${t#"$u"}: bash 3.2 walks the whole text for that, once per mark.
bang_first() ( LC_ALL=C; t=$1
  while :; do
    was=$t; t=${t#"${t%%[![:space:][:cntrl:]]*}"}
    for u in $'\xc2\x85' $'\xc2\xa0' $'\xe1\x9a\x80' $'\xe1\xa0\x8e' $'\xe2\x80'{$'\x80',$'\x81',$'\x82',$'\x83',$'\x84',$'\x85',$'\x86',$'\x87',$'\x88',$'\x89',$'\x8a',$'\x8b',$'\x8c',$'\x8d',$'\x8e',$'\x8f',$'\xa8',$'\xa9',$'\xaf'} \
      $'\xe2\x81\x9f' $'\xe2\x81\xa0' $'\xe3\x80\x80' $'\xef\xbb\xbf'; do case ${t:0:3} in "$u"*) t=${t:${#u}} ;; esac; done
    [ "$t" != "$was" ] || break
  done
  [[ $t == !* ]] )
# plain_text <text> <what>: text pasted into Claude's prompt box doesn't start with "!" and holds no control character but
# newline, tab and CR. A box that starts with "!" is Claude Code's shell mode, so the Enter after the paste would run the
# rest as a shell command on the host; an escape could end the bracketed paste early (ESC [201~) and type the rest as keys.
# A "/" stays allowed: slash commands are sent on purpose. Codex text has its own, stricter check
plain_text() {
  # tr, not ${1//$'\n'/}: bash 3.2 (a Mac's) takes minutes over that on a long text with many lines
  local c
  c=$(printf %s "$1" | LC_ALL=C tr -d '\n\t\r') || die "$2 could not be checked"
  ! bang_first "$1" || die "$2 may not start with \"!\": Claude Code runs a line that starts with ! as a shell command on the host"
  [[ $c != *[[:cntrl:]]* ]] || die "$2 may not hold control characters other than newline, tab and carriage return (an escape could end the paste early and type the rest as keys)"
}
# here_first <name>: a command about an existing session looks for it on this machine first, when only the host file
# names a remote host. A pane's scrub drops REMOTE_SESSION_HOST, so a session on this machine falls back to the host
# file, and without this its calls about its neighbours went to that host and found them "missing". A start, and any
# call with REMOTE_SESSION_HOST set, still goes where the host says.
# The look is here, not in the host-side script, so a call costs one tmux list-panes (two for a session on the default
# server), never a bash and canon's python3 on a Mac: callers poll idle often. It counts what sess and on_default
# would: an events file, rs-<name> (or a --tmux-name session whose marker names its id and creation time) up on the
# socket's server, else (only when none of that name runs there) rs-<name> on the default one, and a pane carrying the
# scrub, so an owner's own same-named session under a stale events file is never one of ours. The tmux calls only read,
# so they skip tm(), the host side's door, which this side doesn't have.
here_first() {
  [ "$HOST" != local ] && [ -z "${REMOTE_SESSION_HOST:-}" ] && command -v tmux >/dev/null 2>&1 || return 0
  local st=$HOME/.local/state/remote-session want="" panes found=""
  [[ $1 =~ $NAME_RE ]] && [ -f "$st/$1.events" ] || return 0
  [ ! -f "$st/$1.plain" ] || IFS= read -r want < "$st/$1.plain" || true
  # pick <name> <marker> <panes>: y or n for the session sess would name (the marker's session first, when there is a
  # marker, else rs-<name>) by whether its pane carries the scrub; nothing when no session of that name runs there
  pick() { awk -F'\t' -v n="$1" -v w="$2" '
    { s = index($3, "unset $(env | awk") ? "y" : "n" }
    w != "" && $1 == n && $2 == w && m == "" { m = s }
    $1 == "rs-" n && r == "" { r = s }
    END { if (m != "") print m; else if (r != "") print r }' <<<"$3"; }
  panes=$(tmux -u ${SOCK:+-L "$SOCK"} list-panes -a -F '#{session_name}'$'\t''#{session_id} #{session_created}'$'\t''#{pane_start_command}' 2>/dev/null) || panes=""
  found=$(pick "$1" "$want" "$panes")
  # as on_default: the default server only when the socket's server runs no session of that name, and there only rs-<name>
  if [ -z "$found" ] && [ -n "$SOCK" ]; then
    panes=$(env -u TMUX tmux -u list-panes -a -F '#{session_name}'$'\t''#{session_id} #{session_created}'$'\t''#{pane_start_command}' 2>/dev/null) || panes=""
    found=$(pick "$1" "" "$panes")
  fi
  # the servers of tmux-socket-also, as find_server looks on them: ours on any of them is here
  local s
  for s in $ALSO; do
    [ "$found" != y ] || break
    panes=$(tmux -u -L "$s" list-panes -a -F '#{session_name}'$'\t''#{session_id} #{session_created}'$'\t''#{pane_start_command}' 2>/dev/null) || continue
    [ "$(pick "$1" "$want" "$panes")" != y ] || found=y
  done
  [ "$found" = y ] || return 0
  echo "remote-session: $1 runs on this machine, so this acts on it here, not on $HOST; set REMOTE_SESSION_HOST=$HOST to reach $HOST's" >&2
  HOST=local
}
# clean_reply: the one place a session's reply is turned into text for the caller's stdout: base64 on stdin, UTF-8 out, every Unicode
# control character (category Cc) dropped but newline and tab, one newline at the end. A reply never reaches stdout any other way
clean_reply() {
  python3 -I -c '
import base64, sys, unicodedata
try:
    t = base64.b64decode(sys.stdin.buffer.read().strip(), validate=True).decode("utf-8", "replace")
except Exception:
    sys.exit(1)
t = "".join(c for c in t if c in "\n\t" or unicodedata.category(c) != "Cc")
sys.stdout.buffer.write(t.rstrip("\n").encode("utf-8") + b"\n")'
}
# ago_text <seconds>: "5s", "3 min", "2h", "4d"
ago_text() {
  local n=$1
  if [ "$n" -lt 60 ]; then echo "${n}s"; elif [ "$n" -lt 3600 ]; then echo "$((n / 60)) min"
  elif [ "$n" -lt 172800 ]; then echo "$((n / 3600))h"; else echo "$((n / 86400))d"; fi
}

# usage_cmd <host's answer> <json: 1 or empty>: prints `usage`'s answer from the host's one line "rs-usage: <session> <read_at> <age_s>
# <5h percent> <5h reset> <7d percent> <7d reset>" (- for none; resets in epoch seconds). The host's clock gave age_s; this machine's
# gives "in", the clock times, the zone and whether a reset has passed, the same comparison in both forms. Exit 5 when the line can't
# be read. Works on bash 3.2 and with BSD and GNU date
usage_cmd() {
  local line=$1 json=$2 tag name at age p5 r5 p7 r7 extra now
  read -r tag name at age p5 r5 p7 r7 extra <<<"$line"
  [ "$tag" = rs-usage: ] && [ -z "$extra" ] && [[ $name =~ ^[A-Za-z0-9._-]+$ ]] && [[ $at =~ ^[0-9]+$ && $age =~ ^[0-9]+$ ]] &&
    [[ $p5 =~ ^(-|[0-9]+(\.[0-9]+)?)$ && $p7 =~ ^(-|[0-9]+(\.[0-9]+)?)$ && $r5 =~ ^(-|[0-9]+)$ && $r7 =~ ^(-|[0-9]+)$ ]] ||
    { echo "remote-session: the host's answer to usage couldn't be read" >&2; return 5; }
  now=$(date +%s)
  if [ -n "$json" ]; then
    printf '{"five_hour":%s,"seven_day":%s,"read_at":%s,"age_s":%s,"session":"%s"}\n' \
      "$(usage_window_json "$p5" "$r5" "$now")" "$(usage_window_json "$p7" "$r7" "$now")" "$at" "$age" "$name"
    return 0
  fi
  echo "usage on $HOST"
  usage_window_text 5-hour "$p5" "$r5" "$now" "%H:%M" 1
  usage_window_text weekly "$p7" "$r7" "$now" "%a %H:%M" ""
  echo "  read $(usage_span "$age") ago, from session $name"
}
# usage_span <seconds>: 45s, 4m, 2h 10m, 1d 3h
usage_span() {
  local n=$1
  if [ "$n" -lt 60 ]; then echo "${n}s"; elif [ "$n" -lt 3600 ]; then echo "$((n / 60))m"
  elif [ "$n" -lt 86400 ]; then echo "$((n / 3600))h $((n % 3600 / 60))m"; else echo "$((n / 86400))d $((n % 86400 / 3600))h"; fi
}
# usage_clock <epoch> <date format>: this machine's local time, GNU date first, then BSD's
usage_clock() { date -d "@$1" +"$2" 2>/dev/null || date -r "$1" +"$2"; }
# usage_window_text <label> <percent> <reset> <now> <date format> <with "in">: one line
usage_window_text() {
  local l=$1 p=$2 r=$3 now=$4 f=$5 inn=$6 s
  if [ "$p" = - ]; then echo "  $l   not reported"; return; fi
  if [ "$r" != - ] && [ "$r" -le "$now" ]; then echo "  $l   reset since this reading"; return; fi
  s="  $l   $p%"
  if [ "$r" != - ]; then s+="   resets $(usage_clock "$r" "$f")"; [ -z "$inn" ] || s+=" (in $(usage_span $((r - now))))"; fi
  echo "$s"
}
# usage_window_json <percent> <reset> <now>: {"percent":23.5,"resets_at":1782338400,"reset_since":false}, percent null once reset
usage_window_json() {
  local p=$1 r=$2 now=$3 since=null
  [ "$p" != - ] || { echo '{"percent":null,"resets_at":null,"reset_since":null}'; return; }
  since=false; if [ "$r" != - ] && [ "$r" -le "$now" ]; then since=true p=null; fi
  [ "$r" != - ] || r=null
  echo "{\"percent\":$p,\"resets_at\":$r,\"reset_since\":$since}"
}

# cloud_reply <name> <token> <n> <address> <page>: the caller's half of reply for a cloud session started with --replies. The host has said where
# the reply is; this fetches that one branch (remote-session-replies) into a temporary folder, reads <name>-<token>/<n>.md and prints it through
# clean_reply. Only an address of the form https://github.com/<owner>/<repo> is used, and nothing else is run; git never asks for a password.
# Exit 0 the reply; 8 no file for the last prompt, or no branch yet; 5 git couldn't read the repo, or the host's answer couldn't be read
cloud_reply() {
  local name=$1 tok=$2 n=$3 addr=$4 page=$5 d rc=0 err tmo="" sz
  [[ $tok =~ ^[A-Za-z0-9]+$ ]] && [[ $n =~ ^[0-9]+$ ]] && [[ $addr =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] ||
    { echo "remote-session: the host's answer to reply couldn't be read" >&2; return 5; }
  command -v git >/dev/null 2>&1 || { echo "remote-session: reply on a cloud session needs git on this machine, to read the reply. Its page: $page" >&2; return 5; }
  command -v timeout >/dev/null 2>&1 && tmo="timeout 60"
  d=$(mktemp -d "${TMPDIR:-/tmp}/rs-reply.XXXXXX") || { echo "remote-session: couldn't make a temporary folder" >&2; return 5; }
  # git never asks: no terminal prompt, no password program, and a stalled link ends after 20s
  gerr() { env -u GIT_DIR -u GIT_WORK_TREE -u GIT_NAMESPACE -u GIT_OBJECT_DIRECTORY -u GIT_INDEX_FILE GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true SSH_ASKPASS=true GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=20 $tmo git "$@"; }
  err=$(gerr ls-remote --exit-code "$addr" refs/heads/remote-session-replies 2>&1 >/dev/null </dev/null) || rc=$?
  if [ "$rc" = 2 ]; then rm -rf "$d"; echo "remote-session: no reply from $name yet: it may still be working, or it ended without pushing one. Its page: $page" >&2; return 8
  elif [ "$rc" != 0 ]; then rm -rf "$d"; echo "remote-session: git couldn't read $addr: $(grep -v '^[[:space:]]*$' <<<"$err" | tail -2 | tr '\n' ' ' | LC_ALL=C tr -d '\000-\010\013-\037\177')Its page: $page" >&2; return 5; fi
  rc=0
  err=$(gerr -C "$d" init -q 2>&1 && gerr -C "$d" fetch -q --no-tags "$addr" remote-session-replies 2>&1 </dev/null) || rc=$?
  if [ "$rc" != 0 ]; then rm -rf "$d"; echo "remote-session: git couldn't read $addr: $(grep -v '^[[:space:]]*$' <<<"$err" | tail -2 | tr '\n' ' ' | LC_ALL=C tr -d '\000-\010\013-\037\177')Its page: $page" >&2; return 5; fi
  # git's own stderr above is cleaned of control characters; a reply is read only up to 1000000 bytes
  sz=$(gerr -C "$d" cat-file -s "FETCH_HEAD:$name-$tok/$n.md" 2>/dev/null) || sz=0
  if [[ $sz =~ ^[0-9]+$ ]] && [ "$sz" -gt 1000000 ]; then rm -rf "$d"; echo "remote-session: the reply from $name is over 1000000 bytes, so it isn't read. Its page: $page" >&2; return 5; fi
  if ! gerr -C "$d" cat-file -p "FETCH_HEAD:$name-$tok/$n.md" > "$d/reply.txt" 2>/dev/null || [ ! -s "$d/reply.txt" ]; then
    rm -rf "$d"; echo "remote-session: no reply from $name yet: it may still be working, or it ended without pushing one. Its page: $page" >&2; return 8
  fi
  base64 < "$d/reply.txt" | tr -d '\n' | clean_reply || rc=$?
  rm -rf "$d"
  [ "$rc" = 0 ] || echo "remote-session: the reply couldn't be read" >&2
  return "$rc"
}
