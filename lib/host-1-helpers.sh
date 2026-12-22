set -uo pipefail
# the tmux server's socket name (tmux -L), empty for tmux's default; every tmux call goes through tm
SOCK=$1; shift; cmd=$1; shift
# dflt: set (by sess, and by reload --all for its default-server pass) when SOCK="" means "tmux's default server, whatever $TMUX says";
# SOCK="" alone is "no socket configured", where a caller inside tmux acts on its own server, as ever
dflt=""
# it never ends a server, or a session it doesn't name: a reviewer's test once took down a host's default server and
# every session on it (tests/unit-tm-guard.sh pins this, and that no other tmux call can end anything)
tm() { case ${1:-} in
    kill-server) fail "remote-session never ends a tmux server" ;;
    kill-session) [[ " $* " == *" -t ="* && " $* " != *" -a "* ]] || fail "remote-session ends only the one session it names, by its exact name" ;;
    if-shell)
      local marked='^#\{==:#\{@rs_cli\}/#\{pid\}/#\{session_id\}/#\{session_created\},codex/([0-9]+)/([\$][0-9]+)/([0-9]+)\}$'
      local early='^#\{==:#\{pid\}/#\{session_id\}/#\{session_created\},([0-9]+)/([\$][0-9]+)/([0-9]+)\}$'
      [[ $# = 7 && $2 = -F && $3 = -t && $4 =~ ^\$[0-9]+$ && $6 = "kill-session -t $4" && -z $7 ]] || fail "refused conditional tmux termination"
      if [[ $5 =~ $marked ]] || [[ $5 =~ $early ]]; then
        [ "${BASH_REMATCH[2]}" = "$4" ] || fail "conditional tmux identity differs from its target"
      else fail "refused conditional tmux identity"; fi ;;
  esac; if [ -n "${dflt:-}" ]; then env -u TMUX tmux -u "$@"; else tmux -u ${SOCK:+-L "$SOCK"} "$@"; fi; }
# bounded <seconds> <program> [args...]: run a program (never a builtin or a shell function: timeout and env both run only
# programs) under timeout where this host has it, else as it is. It keeps a variable out of command position, which start's
# guard refuses
bounded() { local s=$1; shift; if command -v timeout >/dev/null 2>&1; then timeout "$s" "$@"; else env "$@"; fi; }
# scrub: a pane gets the tmux server's environment, and a server started from a Claude session (in local mode, the
# caller often is one) holds that session's variables: CLAUDECODE, CLAUDE_CODE_SESSION_ID, its messaging token. A pane's
# command drops them first, so a new claude never inherits another's identity; a login shell then sets back whatever
# its own profile sets. It drops REMOTE_SESSION_HOST and _RUNS too: they describe the call that started the server (a
# local-mode launcher's REMOTE_SESSION_HOST=local), not the session, so a session that runs remote-session reads its own
# host. REMOTE_SESSION_TMUX_SOCKET stays: it is true of the session, which runs on that server, and a session's own
# remote-session calls (a reload after a deploy) find the other sessions on that server through it.
# The awk ends by printing RS_SCRUB_NONE, a name nothing sets: the pane may run under the server's default shell, and zsh
# refuses a bare unset ("unset:1: not enough arguments", printed in the pane, and the step fails), so the list is never
# empty; unset of a name that isn't set returns 0 (tests/integration-start-zsh.sh checks it in bash and zsh). The text
# "unset $(env | awk" is also the marker on_default and pick read in a pane's start command, so it stays as it is, and a
# pane started before this change (without the END) is found the same way.
# a pane command's first step: cd to the start folder, or say it's gone (and run $2) and wait to be read
GONE="remote-session: start folder is gone"
cd_or_gone() { printf 'cd %q || { echo "%s"; %sexec sleep 600; }; ' "$1" "$GONE" "${2:-}"; }
scrub='unset $(env | awk -F= '"'"'/^(CLAUDECODE|CLAUDE_[A-Za-z0-9_]*|ANTHROPIC_[A-Za-z0-9_]*|REMOTE_SESSION_(HOST|RUNS)|RS_STATUS)=/ {print $1} END {print "RS_SCRUB_NONE"}'"'"'); '
# the runs folder, whose trust is pre-accepted: REMOTE_SESSION_RUNS where this script sees it (local mode, where it runs in
# the caller's own environment; over ssh the variable never reaches the host), else the host's runs file (runs_folder), else $HOME/runs
RUNS=${REMOTE_SESSION_RUNS:-$HOME/runs}
# every session's records; start_dir_ok refuses it, anything below it and anything above it, so no session runs there
STATE=$HOME/.local/state/remote-session
say() { echo "$*"; }
# utf8_count: count UTF-8 code points on stdin without relying on the host's locale.
utf8_count() { LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' '; }
fail() { echo "remote-session: $*" >&2; start_left; exit 5; }
# start's outcome contract: MADE is the tmux session this start made (new_pane sets it). On any failed start, start_left (from
# fail and busy_typing) stops that session if it is still up, then ends stderr with one line: start-left: none (no session this
# start made is running) or running (it made one and couldn't stop it). Once, and only in the start command's own shell: a fail
# inside a $( ) is not start's end
MADE="" SLDONE=""
start_left() {
  [ "${cmd:-}" = start ] && [ -z "$SLDONE" ] && [ "$BASH_SUBSHELL" = 0 ] || return 0
  SLDONE=1
  # a fail with the typing lock held (a fail in put) releases it now, so nothing the EXIT trap would do follows the line
  [ -z "${TLOCK:-}" ] || type_unlock
  local v=none
  if [ -n "$MADE" ] && [ "${cli:-}" = codex ]; then
    [ -n "${CODEX_CREATED:-}" ] && codex_end "${CODEX_NAME:-${S#rs-}}" "$CODEX_CREATED" start || v=running
  elif [ -n "$MADE" ] && tm has-session -t "=$MADE" 2>/dev/null; then
    tm kill-session -t "=$MADE" >/dev/null 2>&1
    ! tm has-session -t "=$MADE" 2>/dev/null || v=running
  fi
  echo "remote-session: start-left: $v" >&2
}
# plain_ours N: a --tmux-name marker names its tmux session by id and creation time (written at start), so a marker left
# by a crash does not claim an owner's later session of the same name
plain_ours() { local want; [ -f "$STATE/$1.plain" ] || return 1; IFS= read -r want < "$STATE/$1.plain"
  [ -n "$want" ] && [ "$want" = "$(tm display-message -p -t "=$1:" '#{session_id} #{session_created}' 2>/dev/null)" ]; }
# slug <name>: refuse anything but a lowercase slug, before a name reaches a path or a tmux target
# namecheck exits by itself: it runs in a subshell here, so its refusal ends through fail (and a start's through its start-left line)
slug() { local m; m=$( (namecheck name "$1" 5) 2>&1 ) || fail "${m#remote-session: }"; }
sess() { dflt=""; slug "$1"; S="rs-$1"; ! plain_ours "$1" || S=$1; EV=$STATE/$1.events; CF=$STATE/$1.cloud; RCREC=$STATE/$1.rc
  # a session started before the socket was set is still on tmux's default server: every command but a start acts on it
  # there, but only when remote-session started it: its events file exists and its pane's start command carries scrub
# (every pane start has since 0.4.0), so an owner's same-named session is never touched, events file or not
  case $cmd in start|cloud) ;; *) if [ -n "${ALSO:-}" ]; then find_server "$1"; elif on_default "$S"; then SOCK=""; dflt=1; fi ;; esac; return 0; }
on_default() { local n=${1#rs-}; [ -n "$SOCK" ] && [ -f "$STATE/$n.events" ] && ! tm has-session -t "=$1" 2>/dev/null &&
  env -u TMUX tmux -u list-panes -a -F '#{session_name} #{pane_start_command}' 2>/dev/null | awk -v s="$1" '$1 == s' | grep -qF 'unset $(env | awk'; }
# With tmux-socket-also (the caller sends its names as ALSO, one a line) a command looks on more than one server. A server here
# is "" (the chosen one when no socket is set: where a bare tmux goes), - (tmux's default, whatever $TMUX says) or a socket name
servers() { echo "$SOCK"; [ -z "$SOCK" ] || echo -; [ -z "${ALSO:-}" ] || printf '%s\n' "$ALSO"; }
use_server() { case $1 in "") ;; -) SOCK=""; dflt=1 ;; *) SOCK=$1; dflt="" ;; esac; }
# panes_of <server>: a line a pane: session name, id and creation time, the server's socket path, the pane's start command
panes_of() {
  local f='#{session_name}'$'\t''#{session_id} #{session_created}'$'\t''#{socket_path}'$'\t''#{pane_start_command}'
  case $1 in
    "") tmux -u list-panes -a -F "$f" ;; -) env -u TMUX tmux -u list-panes -a -F "$f" ;; *) tmux -u -L "$1" list-panes -a -F "$f" ;;
  esac 2>/dev/null
}
# on_server <server> <tmux session> <marker>: that server's socket path when it runs the session as one remote-session started:
# the pane's start command carries scrub, or, for a --tmux-name session, the marker names its id and creation time
on_server() { panes_of "$1" | awk -F'\t' -v s="$2" -v w="$3" '$1 == s && p == "" && (w != "" ? $2 == w : index($4, "unset $(env | awk")) { p = $3 } END { if (p != "") print p }'; }
# find_server <name>: act on the one server that runs the session; on two or more, refuse, naming them (clean takes either, since
# it only asks whether one runs). On none, the chosen server stands, so the command says missing as before
find_server() {
  local n=$1 want="" srv p t seen=" " hits=0 names="" got="" gsrv=""
  [ -f "$STATE/$n.events" ] || return 0
  [ ! -f "$STATE/$n.plain" ] || IFS= read -r want < "$STATE/$n.plain" || true
  while IFS= read -r srv; do
    p="" t=$n
    [ -z "$want" ] || p=$(on_server "$srv" "$n" "$want")
    [ -n "$p" ] || { t=rs-$n; p=$(on_server "$srv" "$t" ""); }
    [ -n "$p" ] || continue
    case $seen in *" $p "*) continue ;; esac; seen+="$p "
    hits=$((hits + 1)); names+="${names:+ and }${p##*/}"; gsrv=$srv; got=$t
  done < <(servers)
  [ "$hits" -le 1 ] || [ "$cmd" = clean ] ||
    fail "$n runs on more than one tmux server ($names), so nothing was done; end one by hand with tmux kill-session -t =$got (add -L and its socket name for one not on the default server)"
  [ "$hits" = 0 ] || { S=$got; use_server "$gsrv"; }
}
# stale_marker <name>: stop drops a --tmux-name marker whose session is gone. With more servers to look on, the chosen one not
# having it proves nothing, so the marker stays: plain_ours checks the id it holds, so a stale one is ignored
stale_marker() { [ -n "${ALSO:-}" ] || [ ! -f "$STATE/$1.plain" ] || plain_ours "$1" || rm -f "$STATE/$1.plain"; }
# no_other <name>: start and cloud refuse a name that already runs where another command would find it
no_other() {
  local srv
  on_default "$S" && fail "$1 is already running, on tmux's default server (started before the socket was set); stop it first"
  for srv in ${ALSO:-}; do
    [ "$srv" = "$SOCK" ] || [ -z "$(on_server "$srv" "$S" "")" ] || fail "$1 is already running, on the tmux server $srv (tmux-socket-also); stop it first"
  done
}
# list_all: the sessions, one a line with its state; cloud records last
list_all() {
  local f n failed=0
  if [ -n "${ALSO:-}" ]; then list_servers || failed=5; else
    { tm ls -F '#{session_name}' 2>/dev/null || true; } | sed -n 's/^rs-//p' | (
      failed=0
      while read -r n; do sess "$n"; codex_list_line "$n" || failed=5; done
      return "$failed"
    ) || failed=5
    # ours on the default server, from before the socket was set (sess moves to that server for each)
    if [ -n "$SOCK" ]; then
      { env -u TMUX tmux -u ls -F '#{session_name}' 2>/dev/null || true; } | sed -n 's/^rs-//p' | (
        failed=0
        while read -r n; do
          if on_default "rs-$n"; then ( sess "$n"; codex_list_line "$n" '(default socket)' ) || failed=5; fi
        done
        return "$failed"
      ) || failed=5
    fi
    # sessions started with --tmux-name: a marker per name, listed when its tmux session is up
    for f in "$STATE"/*.plain; do
      [ -f "$f" ] || continue; n=$(basename "$f" .plain)
      if plain_ours "$n"; then sess "$n"; codex_list_line "$n" || failed=5; fi
    done
    hand_started_local
  fi
  for f in "$STATE"/*.cloud; do [ -f "$f" ] && echo "$(basename "$f" .cloud) cloud $(cut -d' ' -f2 "$f")"; done
  return "$failed"
}
# list_servers: each server's sessions with its socket's name. The chosen server shows every rs- session, as before; the others
# only those remote-session started. A server reached by two names is read once
list_servers() {
  local srv panes p s idc start n want hs seen=" " chosen=1 failed=0
  while IFS= read -r srv; do
    panes=$(panes_of "$srv" | awk -F'\t' '!x[$1]++') || panes=""
    p=$(awk -F'\t' 'NR == 1 { print $3 }' <<<"$panes")
    if [ -n "$p" ] && [[ $seen != *" $p "* ]]; then
      seen+="$p "; hs=""
      while IFS=$'\t' read -r s idc _ start; do
        want=""; [ ! -f "$STATE/$s.plain" ] || IFS= read -r want < "$STATE/$s.plain" || true
        if [ -n "$want" ] && [ "$want" = "$idc" ]; then n=$s
        elif [[ $s == rs-* ]] && { [ -n "$chosen" ] || { [ -f "$STATE/${s#rs-}.events" ] && [[ $start == *'unset $(env | awk'* ]]; }; }; then n=${s#rs-}
        else hs+="${idc%% *}"$'\t'"$s"$'\n'; continue; fi
        ( use_server "$srv"; S=$s; EV=$STATE/$n.events; codex_list_line "$n" "(${p##*/} socket)" ) </dev/null || failed=5
      done <<<"$panes"
      hand_started_pass "$srv" "$p" "$hs"
    fi
    chosen=""
  done < <(servers)
  return "$failed"
}

# A cloud session is a record, not a tmux session: $CF holds "<session id> <url> <dir>".
cloud_url() { cut -d' ' -f2 "$CF"; }
no_cloud() { [ -f "$CF" ] && fail "$1 is a cloud session ($(cloud_url)); there is no API to $2 it, so read its results from git or the page"; return 0; }
# trust <dir>: accept folder trust for this one folder (under $RUNS, or below the home folder for start), before claude
# starts there. A new git
# repo there stops at the trust prompt even though $RUNS itself is trusted (seen 2026-09-30), and so does a
# folder Claude Code has already recorded as untrusted, since that false outranks the trust above it (seen 2026-10-13).
# debt: rewrites ~/.claude.json while other sessions may write it too; the replace is atomic, but a
# concurrent write can be lost. Upgrade: a claude CLI flag for trust, if one appears.
trust() {
  python3 -I - "$1" <<'PY' || fail "couldn't record folder trust for $1"
import json, os, sys
p = os.path.expanduser("~/.claude.json"); d = json.load(open(p))
d.setdefault("projects", {}).setdefault(sys.argv[1], {})["hasTrustDialogAccepted"] = True
t = p + ".rs-tmp"; json.dump(d, open(t, "w"), indent=2); os.chmod(t, os.stat(p).st_mode); os.replace(t, p)
PY
}
# canon <path>: the absolute path with symlinks resolved, whether or not it exists yet: GNU realpath -m, else Python's
# realpath (macOS's realpath has no -m), so a link can't carry a dir outside $RUNS past the check
canon() { realpath -m "$1" 2>/dev/null || python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
# the trust root is compared, and recorded, as claude sees it: canonical, with no trailing slash. Before, a $RUNS
# reached through a link (a Mac's /tmp and /var, a linked home) or written with a trailing slash refused every start
RUNS=$(canon "$RUNS")
# where start may run: under $RUNS, or in any folder below the account's home (a caller that picks its own workspace, ~/proj/<repo>-worktrees/<name>), never the home folder itself, since trust on a folder
# counts for every folder under it. trust then accepts that one folder. Anywhere else is refused, and so are $STATE,
# the folders under it and the folders it is under: a session there, trusted, could rewrite every session's records.
start_dir_ok() {
  local home state; home=$(canon "$HOME") state=$(canon "$STATE")
  [ "$1" = "$home" ] && fail "$1 is the home folder; trust there would cover every folder under it, so start in a folder below it"
  [[ $1 == "$state" || $1 == "$state"/* || $state == "$1"/* ]] &&
    fail "$1 holds remote-session's own records ($state); a session there could rewrite them, so start in another folder"
  [[ $1 == "$RUNS"/* ]] && return 0
  [[ $1 == "$home"/* ]] && return 0
  fail "$1 is outside $home and $RUNS; start in a folder under one of them, where start accepts folder trust for that one folder"
}
# the host's own config folder: remote() passes no $CONF, so the host works it out the way the client does (the same folder in local mode)
RCF=${XDG_CONFIG_HOME:-$HOME/.config}/remote-session
# runs_folder: sets RUNS from $RCF/runs when REMOTE_SESSION_RUNS is unset and the file is there. Only preflight, start and
# cloud call it, before they use RUNS or make anything, so a bad file strands no running session. A bad file fails,
# never falls back to $HOME/runs: claude trusts every folder under the runs folder, so what it may name is narrow.
runs_folder() {
  local f=$RCF/runs l p="" n=0 c rc
  [ -z "${REMOTE_SESSION_RUNS:-}" ] || return 0
  [ -e "$f" ] || [ -L "$f" ] || return 0
  [ -f "$f" ] && [ -r "$f" ] || fail "runs file $f: can't be read as a file"
  while IFS= read -r l || [ -n "$l" ]; do
    l=${l#"${l%%[![:space:]]*}"}; l=${l%"${l##*[![:space:]]}"}
    case $l in ""|"#"*) continue ;; esac
    p=$l n=$((n + 1))
  done < "$f"
  [ "$n" != 0 ] || fail "runs file $f: names no path"
  [ "$n" = 1 ] || fail "runs file $f: names more than one path"
  case $p in
    "~/"*) p=$HOME/${p#??} ;;
    /*) ;;
    *) fail "runs file $f: $p is not an absolute path (start it with / or ~/)" ;;
  esac
  [ -d "$p" ] || fail "runs file $f: $p is not an existing folder"
  c=$(canon "$p")
  # folders are compared as files, not as text: a Mac's disk ignores letter case, so ~/.SSH is ~/.ssh
  rc=$(python3 -I - "$c" "$HOME" "$STATE" "$HOME/.claude" "$HOME/.ssh" "$RCF" <<'PY'
import os, sys
c, home, kept = sys.argv[1], sys.argv[2], sys.argv[3:]
def same(a, b):
    try: return os.path.samefile(a, b)
    except OSError: return a == b
def up(p):
    while True:
        yield p
        if os.path.dirname(p) == p: return
        p = os.path.dirname(p)
def verdict():
    if same(c, "/"): return "root"
    if same(c, home): return "home"
    for d in map(os.path.realpath, kept):
        if any(same(a, d) for a in up(c)) or any(same(a, c) for a in up(d)): return "kept " + d
    s = os.stat(c)
    return "owner" if s.st_uid != os.geteuid() else "write" if s.st_mode & 0o022 else "ok"
print(verdict())
PY
  )
  case $rc in
    ok) RUNS=$c ;;
    root) fail "runs file $f: $p is the filesystem root" ;;
    home) fail "runs file $f: $p is the home folder; trust there would cover every folder under it" ;;
    "kept "*) fail "runs file $f: $p may not be, hold or sit in ${rc#kept }" ;;
    owner) fail "runs file $f: $p is not owned by this account" ;;
    write) fail "runs file $f: $p is group- or world-writable (chmod go-w it)" ;;
    *) fail "runs file $f: couldn't check $p (is python3 there?)" ;;
  esac
}
# urlkey <url-or-path>: its last two path parts, without .git or a trailing slash, so scp-style, https, ssh:// and alias forms of one repo match
urlkey() { local u=${1%/} r; u=${u%.git}; u=${u%/}; u=${u//://}; r=${u%/*}; echo "${r##*/}/${u##*/}"; }
# bases: the checkouts listed in $RCF/bases, one per line, canonical, comments and blanks dropped
bases_list() { local l; [ -f "$RCF/bases" ] || return 0
  while IFS= read -r l || [ -n "$l" ]; do l=${l%%#*}; l=$(echo "$l" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'); [ -n "$l" ] || continue
    [[ $l == /* ]] && canon "$l"; done < "$RCF/bases"; }
# default_remote <checkout>: origin when it has one, else its first remote, else nothing
default_remote() { local r; r=$(git -C "$1" remote 2>/dev/null) || return 0
  if grep -qx origin <<<"$r"; then echo origin; else head -1 <<<"$r"; fi; }
# base_for <main>: sets BASE and BREMOTE (the remote to fetch) and returns 0 when <main> names exactly one base clone: an
# absolute path that is a checkout is its own base; a URL matches a listed base whose remote URLs share its urlkey
base_for() { BASE="" BREMOTE=""; local m=$1 b key n=0 f r u top
  if [[ $m == /* ]]; then
    b=$(canon "$m"); top=$(git -C "$b" rev-parse --show-toplevel 2>/dev/null) || return 1
    [ "$(canon "$top")" = "$b" ] || return 1
    BASE=$b; BREMOTE=$(default_remote "$b"); return 0
  fi
  key=$(urlkey "$m")
  while IFS= read -r b; do [ -n "$b" ] || continue
    git -C "$b" rev-parse --git-dir >/dev/null 2>&1 || continue
    f=""; for r in $(git -C "$b" remote 2>/dev/null); do u=$(git -C "$b" remote get-url "$r" 2>/dev/null) || continue
      [ "$(urlkey "$u")" = "$key" ] && { f=$r; break; }; done
    [ -z "$f" ] || { n=$((n + 1)); BASE=$b; BREMOTE=$f; }
  done < <(bases_list | awk '!seen[$0]++')
  [ "$n" = 1 ] || { BASE=""; BREMOTE=""; return 1; }
}
# PT is a tmux target that reload --all sets to a pane id, for a pane of a session remote-session didn't start
pane() { tm capture-pane -p -t "${PT:-=$S:}" 2>/dev/null; }
# nodim [capture-pane args]: the pane without the escape codes, and without dim text in the prompt box. Claude draws a
# suggested prompt (and its placeholder, Try "fix typecheck errors") dim in an empty box, and plain text can't tell
# it from typed words. A line's dim spans are cut only between the last two borders, so dim text elsewhere stays.
# With GHOST=1 it also ends with the cut text on one `ghost: <text>` line (after the screen's trailing blank lines are
# dropped, so the line is the last); with GHOST unset the output is exactly what it was before screen --ghost. input_text clears GHOST, so one set in the environment never reaches it.
nodim() {
  tm capture-pane -p -e "$@" -t "${PT:-=$S:}" 2>/dev/null | LC_ALL=C awk -v ghost="${GHOST:-}" '
    # OSC sequences (a hyperlink is ESC ] 8 ; ; url, then BEL or ESC \) carry no text, and would print as raw codes
    { x = $0; gsub(/\033\][^\033\007]*(\007|\033\\)/, "", x); raw[NR] = x; p = x; gsub(/\033\[[0-9:;]*m/, "", p); l[NR] = p; if (p ~ /^────────/) b[++n] = NR }
    function trim(t) { gsub(/^( |\302\240)+|( |\302\240)+$/, "", t); return t }
    END { for (i = 1; i <= NR; i++) {
            r = raw[i]; out = ""; gl = ""
            # dim can open on one line and close on the next (tmux draws the reset after the line break), so its state carries
            while (match(r, /\033\[[0-9:;]*m/)) {
              if (!dim || !(n >= 2 && i > b[n-1] && i < b[n])) out = out substr(r, 1, RSTART - 1); else gl = gl substr(r, 1, RSTART - 1)
              c = substr(r, RSTART + 2, RLENGTH - 3); r = substr(r, RSTART + RLENGTH)
              k = split(c, a, ";"); if (c == "") dim = 0
              # 38 and 48 take a colour: 5;n or 2;r;g;b, whose numbers are not attributes
              for (j = 1; j <= k; j++) { if (a[j] == 38 || a[j] == 48 || a[j] == 58) j += (a[j+1] == 5) ? 2 : 4
                else if (a[j] == 2) dim = 1; else if (a[j] == 0 || a[j] == 22) dim = 0 } }
            if (!dim || !(n >= 2 && i > b[n-1] && i < b[n])) out = out r; else gl = gl r
            if (!ghost) { print out; continue }
            held[++m] = out; gl = trim(gl); if (gl != "") g = (g == "" ? gl : g " " gl) }
          if (ghost) { while (m > 0 && held[m] == "") m--
            for (i = 1; i <= m; i++) print held[i]
            if (g != "") print "ghost: " g } }'
}
# Each session runs with hooks (passed by --settings, for that session only) that append one line
# per event to $EV: the programmatic record of what it is doing. The screen is only a fallback.
ev_file() { EV=$STATE/$1.events; }
last_event() { tail -1 "$EV" 2>/dev/null | cut -d' ' -f2; }
# uptime_load: the 1-minute figure from uptime's text on stdin, a Mac's "load averages: 11.02 9.8 8.1" or Linux's "load average:
# 0.10, 0.20, 0.30", a decimal comma kept ("1,23 1,45" on a Mac, "0,10, 0,20" on Linux): the first field, less a trailing comma
uptime_load() { sed -n 's/.*load averages*: *//p' | awk '{print $1}' | sed 's/,$//'; }
# load_avg: the host's 1-minute load average, a number alone, from /proc/loadavg (Linux) or uptime (a Mac), or "unknown"; the
# caller writes its own label
load_avg() {
  local l=""
  if [ -r /proc/loadavg ]; then l=$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)
  else l=$(uptime 2>/dev/null | uptime_load); fi
  [[ $l =~ ^[0-9]+([.,][0-9]+)?$ ]] || l=unknown
  echo "$l"
}
# start_missing <pane text>: why a start's wait ran out: which of its two signs was missing (the SessionStart event, the ❯
# prompt, or both), the last event seen and the load average
start_missing() {
  local ev=no pr=no le what; le=$(last_event)
  [ "$le" = SessionStart ] && ev=yes
  grep -qE '^❯' <<<"$1" && pr=yes
  # a SessionStart that came, followed by another event, is not the one start waits for; say so rather than "no SessionStart"
  what='no SessionStart event'; [ "$ev" = yes ] || ! grep -q ' SessionStart$' "$EV" 2>/dev/null || what="SessionStart not the last event"
  case $ev$pr in noyes) printf '%s' "$what" ;; yesno) printf 'no ❯ prompt' ;; *) printf '%s and no ❯ prompt' "$what" ;; esac
  printf '; last event: %s; load average: %s' "${le:-none}" "$(load_avg)"
}
last_time() { tail -1 "$EV" 2>/dev/null | cut -d' ' -f1; }
events() { [ -f "$EV" ] && wc -l < "$EV" | tr -d ' ' || echo 0; }
# turn_ended: the last line above the prompt box is a finished-turn line ("✻ <any word> for 2s ·
# done 10:10 PM"), which Claude draws after a finished or denied turn, or "⎿ Interrupted" after a
# Ctrl-C mid-tool (which draws no done line). While a turn runs, that
# spot holds the spinner or the turn's own output instead. Only the " · done <time>" part is read.
# Up to 4 notice lines (effort, "Update installed", a usage banner) may sit between the done line and the box.
# (The border is matched literally: the host's mawk has no {n}, and ─ is several bytes anyway.
# After ⎿ comes a no-break space, so no literal spaces there either.)
# GNU date first, then BSD date (-r epoch) for local mode on a Mac; tests/unit-turn-ended.sh checks both, the BSD one through a stand-in.
# debt: awk as Debian's mawk and macOS's awk run it; another awk is untested.
turn_ended() {
  local p since; p=$(pane)
  # while a turn runs the status line says "esc to interrupt" (not always drawn, so only a veto)
  grep -v '^[[:space:]]*$' <<<"$p" | tail -1 | grep -q 'esc to interrupt' && return 1
  # a done line counts only if its clock time is no earlier than the last event's, so an old
  # one (or one the model is quoting) can't end a newer turn; $1 is that event's epoch
  # no event time (a session with no hook log): any done line counts; epoch 0 would read as the local clock at the epoch
  if [ -n "${1:-}" ]; then since=$({ date -d "@$1" '+%H %M' 2>/dev/null || date -r "$1" '+%H %M'; } | awk '{ print $1 * 60 + $2 }'); else since=0; fi
  awk -v since="$since" '/^────────/ { b[++n] = NR } { l[NR] = $0 }
    END { if (n < 2) exit 1
          for (i = b[n-1] - 1; i > 0; i--) {
            if (l[i] ~ /^[[:space:]]*$/ || l[i] ~ /context used[[:space:]]*$/) continue
            if (l[i] ~ /^ *⎿[^A-Za-z]*Interrupted/) exit 0
            if (!match(l[i], / · done [0-9]+:[0-9][0-9] [AP]M/)) {
              # a notice between the done line and the box (effort, update, usage banner) is not part of the turn: skip up to 4, but never
              # past the prompt echo or the turn output, so an older done line cannot end a running turn
              if (l[i] ~ /^ *(❯|>|⏺|⎿|●|✻|✽|✶|✳|✢|\*)/ || ++skipped > 4) exit 1
              continue }
            if (match(l[i], / · done [0-9]+:[0-9][0-9] [AP]M/)) {
              c = substr(l[i], RSTART, RLENGTH); sub(/.*done /, "", c); split(c, t, /[: ]/)
              m = (t[1] % 12) * 60 + t[2] + (t[3] == "PM" ? 720 : 0)
              exit (m >= since || since - m > 720) ? 0 : 1 }   # > 720: the turn crossed midnight
            exit 1 }
          exit 1 }' <<<"$p"
}
# ended_twice <epoch>: turn_ended on two reads a second apart, for a streaming turn whose output
# happens to end in such a line (a reviewer quoting this tool would print both kinds)
ended_twice() { turn_ended "$1" && sleep 1 && turn_ended "$1"; }
# input_text: what sits in the prompt box (between its two borders), without the prompt mark. An interrupted turn puts
# a queued message back there. Dim text (a suggested prompt, a placeholder) is left out, whether or not suggestions are off
input_text() {
  # LC_ALL=C and \302\240: on some hosts Claude pads the empty prompt with a no-break space, which mawk's [[:space:]] misses
  GHOST= nodim | LC_ALL=C awk '/^────────/ { b[++n] = NR } { l[NR] = $0 }
    END { if (n < 2) exit
          for (i = b[n-1] + 1; i < b[n]; i++) { s = l[i]; sub(/^([ \t]|\302\240)*(>|❯)?([ \t]|\302\240)*/, "", s); if (s != "") print s } }'
}
# pane_footer: of a pane on stdin, the last line that is neither blank nor a border. A later Claude Code draws a border line under a
# dialog's hint, and it may carry the session's title (─── 🐾 name ─): after trimming, a border starts with ─ and holds only ─, spaces
# and at most one run of title text. The one reader of the pane's footer, for dialog_open and rc_menu_open (tests/unit-dialog-state.sh
# fails on a second copy). (LC_ALL=C and \302\240: a line of only the no-break space Claude pads some hosts' empty prompt with is blank)
pane_footer() {
  LC_ALL=C awk '{ t = $0; gsub(/\302\240/, " ", t); gsub(/─/, "\001", t); sub(/^[ \t]+/, "", t) }
    t ~ /^\001/ { gsub(/^[\001 \t]+|[\001 \t]+$/, "", t); if (!index(t, "\001")) t = "" }
    t != "" { l = $0 } END { print l }'
}
# dialog_open: any dialog (/help, a menu, a permission prompt) that Escape would close. A dialog replaces the prompt box,
# so its hint, "Esc to cancel" or "Esc to close" (lowercase "esc" in 2.1.346), is the pane's footer (pane_footer: without it, the dialog's own lines between the last two
# borders read as a draft); the same words quoted in the transcript above the prompt box are not a dialog. /remote-control's menu is one too:
# its hint is "Esc to continue" (or "Esc to close", 2.1.327; lowercase "esc" in 2.1.346), which rc_menu_open reads
# debt: the footer's placement was read from Claude Code 2.1.317 ("Esc to cancel"), 2.1.327 ("Esc to close") and 2.1.346 (lowercase "esc") screens, tests/fixtures-dialog; upgrade: remote-session-state-redesign
# tests/live.sh keeps its own copy of the footer words (it can't call dialog_open); tests/unit-dialog-footers.sh fails when they differ
dialog_open() { pane | pane_footer | grep -qE '[Ee]sc to (cancel|close)' || rc_menu_open; }
# idle_or_dialog: the word for a finished turn: idle, or dialog when one is open on top of it
idle_or_dialog() { if dialog_open; then echo dialog; else echo idle; fi; }
# at_prompt: a Yes option plus a cancel hint in the pane's footer; quoted hints above the prompt box do not count.
at_prompt() { local p; p=$(pane); grep -qE '1\. Yes' <<<"$p" && pane_footer <<<"$p" | grep -q '[Ee]sc to cancel'; }
# pf_fix onboarding|trust: the fix preflight adds to that FAIL line; it reads preflight's tr, own and home. --home changes
# only HOME, so for another home a plain claude would write the caller's own config
pf_fix() {
  local how="as this account" then=" and finish the first-run screens"
  [ -n "$own" ] || how="with HOME set to $home (as its owner, if that is another account)"
  [ "$1" != trust ] || then=", answer Yes to trusting it, then type /exit"
  echo "; fix: $how, run \`claude\` once in $tr in a plain terminal (make the folder if it is missing)$then"
}
# pf_login_expiry: read auth-status JSON on stdin; only an aware ISO timestamp produces a UTC date.
pf_login_expiry() {
  python3 -I -c '
import datetime as dt, json, re, sys
try:
    raw = json.load(sys.stdin).get("loginExpiresAt")
    if not isinstance(raw, str): sys.exit()
    stamp = re.sub(r"\.(\d+)(?=[+-])", lambda m: "." + (m[1] + "000000")[:6], raw.replace("Z", "+00:00"))
    end = dt.datetime.fromisoformat(stamp)
    if end.tzinfo is None: sys.exit()
    end = end.astimezone(dt.timezone.utc)
    seconds = (end - dt.datetime.now(dt.timezone.utc)).total_seconds()
    print("ended" if seconds <= 0 else "soon" if seconds <= 7 * 86400 else "ends",
          end.strftime("%Y-%m-%d"))
except (ValueError, TypeError, AttributeError, OverflowError):
    pass
' 2>/dev/null
}
# pf_claude_login <auth status>: add a known expiry date; warnings keep the existing login result.
pf_claude_login() {
  local as=$1 method expiry="" when day
  case $as in
    *'"loggedIn": true'*)
      method=$(printf %s "$as" | sed -n 's/.*"authMethod": *"\([^"]*\)".*/\1/p')
      command -v python3 >/dev/null 2>&1 && expiry=$(printf %s "$as" | pf_login_expiry)
      read -r when day <<<"$expiry"
      case $when in
        soon) echo "  warn  logged in, $method; ends $day; run \`claude auth login\` as this account" ;;
        ended) echo "  warn  logged in, $method; login ended $day; run \`claude auth login\` as this account" ;;
        ends) ok "logged in, $method; ends $day" ;;
        *) ok "logged in, $method" ;;
      esac ;;
    *) no "not logged in: run \`claude auth login\` as this account" ;;
  esac
}
# pf_codex_probe <command>: bound probes where timeout exists, with the selected home and no inherited Codex home.
pf_codex_probe() {
  if [ -n "$home_given" ]; then bounded 30 env -u CODEX_HOME HOME="$home" bash -lc "$1" 2>&1
  else bounded 30 env HOME="$home" bash -lc "$1" 2>&1; fi
}
# pf_codex: the provider's status text may contain private account details. Use only its exit code.
pf_codex() {
  local cb v
  cb=$(bash -lc 'command -v codex' 2>/dev/null) || cb=""
  if [ -z "$cb" ]; then no "codex not on a login shell's PATH"; return; fi
  if v=$(pf_codex_probe "$(printf %q "$cb") --version"); then
    v=$(grep -m1 -oE '^codex-cli [0-9]+\.[0-9]+\.[0-9]+' <<<"$v") || v=""
    [ -n "$v" ] && ok "$v" || no "codex version unreadable"
  else no "codex version unavailable"; fi
  if pf_codex_probe "$(printf %q "$cb") login status" >/dev/null 2>&1; then ok "codex signed in"
  else no "codex not signed in: run \`codex login\` as this account"; fi
}
# CLAUDE_MIN: the oldest Claude Code supported on a host; stop's interrupt handling was written against it
CLAUDE_MIN=2.1.296
# pf_version <what `claude --version` printed>: preflight's row for it; below CLAUDE_MIN fails, an unreadable one doesn't
pf_version() {
  local v a b c x y z
  v=$(grep -m1 -oE '^[0-9]+\.[0-9]+\.[0-9]+' <<<"$1") || { echo "  ?     claude: version unknown, so $CLAUDE_MIN or later was not checked (--version said: $(head -c 120 <<<"$1" | tr '\n' ' '))"; return 0; }
  IFS=. read -r a b c <<<"$v"; IFS=. read -r x y z <<<"$CLAUDE_MIN"
  if (( 10#$a > x || (10#$a == x && (10#$b > y || (10#$b == y && 10#$c >= z))) )); then ok "claude $(grep -m1 "^$v" <<<"$1")"
  else no "claude $v is older than $CLAUDE_MIN, the oldest supported: run \`claude update\` as this account"; fi
}
# limit_shown: the last line above the prompt box is Claude's notice that a usage limit stopped it ("Usage limit
# reached · limit resets 5pm", "Claude usage limit reached. Your limit will reset at 5pm", "5-hour limit reached ·
# resets 3pm", "You've hit your limit · resets 3pm"). A turn cut off by a limit fires no Stop hook and draws no done
# line, so without this the session reads busy until it resets. Claude also names a limit and its reset while it keeps
# working ("You've used 90% of your weekly limit", "Now using usage credits · Your limit resets", "Lower-priority mode
# is back on until your limit resets", "Fable limit reached · continuing on Opus"), so only the stopping wordings count
# debt: a list of Claude's wordings, read from its binary (2.1.296); upgrade: a hook or status field for a limit stop
limit_shown() {
  local p; p=$(pane)
  grep -v '^[[:space:]]*$' <<<"$p" | tail -1 | grep -q 'esc to interrupt' && return 1
  awk '/^────────/ { b[++n] = NR } { l[NR] = $0 }
    END { if (n < 2) exit 1
          for (i = b[n-1] - 1; i > 0; i--) {
            if (l[i] ~ /^[[:space:]]*$/ || l[i] ~ /context used[[:space:]]*$/) continue
            s = tolower(l[i])
            if (s ~ /continuing on|usage credits|lower-priority|lower priority/) exit 1
            exit (s ~ /usage limit reached|[0-9]-hour limit reached|weekly limit reached|you[^ ]*ve hit your (weekly |session )?limit/) ? 0 : 1 }
          exit 1 }' <<<"$p"
}
# screen_state: the fallback when there's no hook log, and the wait after an interrupt (no hook fires)
screen_state() { if at_prompt; then echo permission; elif turn_ended "$(last_time)"; then idle_or_dialog; else echo busy; fi; }
# update_shown: Claude Code's notice that it installed an update the running claude doesn't have yet
# ("✔ Update installed · Restart to apply"), read below the last line that launched claude, so an earlier claude's
# screen left in the pane never counts
update_shown() { pane | awk '/RS_EVENTS=/ {n = 0} {l[++n] = $0} END {for (i = 1; i <= n; i++) print l[i]}' | grep -qE 'Update installed.*Restart to apply'; }
# claude_name <comm>: whether a process name is claude's: "claude" (an npm install) or its version ("2.1.296", which is how
# the native installer's binary shows on a Mac)
claude_name() { local b=${1##*/}; [ "$b" = claude ] || [[ $b =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }
# claude_alive: a claude process under the pane's shell, found by the process table rather than by what the screen or the
# pane's foreground name says; read twice, a moment apart, so a process caught mid-exec doesn't read as gone
claude_alive() {
  local pp try pid ppid comm kids all
  pp=$(tm display -p -t "=$S:" '#{pane_pid}' 2>/dev/null); [ -n "$pp" ] || return 1
  for try in 1 2; do
    all=$(ps -A -o pid= -o ppid= -o comm= 2>/dev/null) || return 1
    kids=" $pp "
    claude_name "$(ps -p "$pp" -o comm= 2>/dev/null)" && return 0   # a pane that is claude itself (exec claude)
    # walk down the tree from the pane's shell; a child is listed after its parent often but not always, so go until nothing is added
    for _ in 1 2 3 4 5 6; do
      while read -r pid ppid comm; do
        [[ $kids == *" $ppid "* && $kids != *" $pid "* ]] && { kids+="$pid "; claude_name "$comm" && return 0; }
      done <<<"$all"
    done
    [ "$try" = 2 ] || sleep 0.3
  done
  return 1
}
# pane_has_claude <pid>: that pid is a claude process, and it is the pane's own program or runs under it
pane_has_claude() {
  local p=$1 top i
  [[ $p =~ ^[0-9]+$ ]] && claude_name "$(ps -o comm= -p "$p" 2>/dev/null)" || return 1
  top=$(tm display -p -t "=$S:" '#{pane_pid}' 2>/dev/null)
  for i in 1 2 3 4 5 6 7 8; do
    [ "$p" = "$top" ] && return 0
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
    [[ $p =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ] || return 1
  done
  return 1
}
# status_state: the one reader of the status file the mod writes (host-0-mod.sh). Sets SW to its idle, busy or permission
# when the file is whole, from the claude in this pane and no older than the events journal, else to nothing; SPS to its
# permission_source; SNOTE to what idle --why says about the file. It keeps nothing between calls
status_state() {
  SW="" SPS="" SNOTE="no status file"
  [ "${REMOTE_SESSION_STATE_SOURCE:-auto}" != screen ] || { SNOTE="status file off"; return 0; }
  [[ ${EV:-} == *.events && -f $EV ]] || return 0
  local f=${EV%.events}.status a b k v st="" written="" prompts="" pid="" aborted="" seq="" count last endt lt lk now
  [ -f "$f" ] || return 0
  SNOTE="status file not usable"
  # two reads that agree, and end= equal to seq= on the last line: one whole snapshot
  a=$(cat "$f" 2>/dev/null) b=$(cat "$f" 2>/dev/null)
  [ "$a" = "$b" ] || return 0
  while IFS='=' read -r k v; do
    case $k in state) st=$v ;; written) written=$v ;; prompts) prompts=$v ;; pid) pid=$v ;; aborted) aborted=$v ;;
      permission_source) SPS=$v ;; seq) seq=$v ;; esac
  done <<<"$a"
  [[ $seq =~ ^[0-9]+$ && ${a##*$'\n'} == "end=$seq" && $written =~ ^[0-9]+$ ]] || return 0
  now=$(date +%s); SNOTE="status file age $(( now - written ))s"
  pane_has_claude "$pid" || return 0
  case $st in idle|busy|permission) ;; *) return 0 ;; esac
  # the journal: prompts since the last SessionStart or SessionEnd, the last SessionEnd's time, and the last line
  read -r count endt lt lk <<<"$(awk '$2 == "SessionStart" || $2 == "SessionEnd" { n = 0 } $2 == "UserPromptSubmit" { n++ }
    $2 == "SessionEnd" { e = $1 } NF { t = $1; k = $2 } END { print n + 0, e + 0, t + 0, k }' "$EV")"
  # written after the last /clear (its SessionEnd), with every prompt counted, and no line from a later second
  [ "$written" -gt "$endt" ] && [ "$prompts" = "$count" ] && [ "$lt" -le "$written" ] || return 0
  if [ "$lt" = "$written" ] && ! { [ "$st" = idle ] && [ "$aborted" = true ]; }; then
    # whole seconds can't order the two, so they must agree (an interrupt fires no hook: its idle file stands)
    case $lk in UserPromptSubmit|PreToolUse|PostToolUse|Approved) last=busy ;; Permission) last=permission ;;
      Stop|SessionStart|Interrupted) last=idle ;; *) return 0 ;; esac
    [ "$st" = "$last" ] || return 0
  fi
  SW=$st
}
# state_why: "<state word> <source> <note on the status file>". tmux says whether claude is alive and the screen whether a
# usage limit stopped it; then the status file, else the hook log, else the screen. source: status, events or screen
state_why() {
  status_state
  tm has-session -t "=$S" 2>/dev/null || { echo "missing screen $SNOTE"; return; }
  # the pane's program is claude: an npm install runs as "claude", the native installer's binary is named for its
  # version ("2.1.296"), which is how it shows on a Mac
  c=$(tm display -p -t "=$S:" '#{pane_current_command}')
  # a name that isn't claude's is only a hint: the pane's foreground can read as a shell or "tmux" for a moment around the
  # launch, so "exited" needs the process itself gone from the pane
  claude_name "$c" || claude_alive || { echo "exited screen $SNOTE"; return; }
  # a usage limit fires no hook, so only the screen tells it, whatever the last event was
  ! at_prompt && limit_shown && { echo "limit screen $SNOTE"; return; }
  case $SW in
    idle) echo "$(idle_or_dialog) status $SNOTE"; return ;;
    busy) echo "busy status $SNOTE"; return ;;
    # permission_source=screen: approving by hand raises no mod event, so the pane has the last word on this one
    permission) if [ "$SPS" != screen ] || at_prompt; then echo "permission status $SNOTE"; return; fi ;;
  esac
  case $(last_event) in
    UserPromptSubmit|PreToolUse|PostToolUse|Approved|Denied|Permission|Stop|SessionStart|Interrupted|SessionEnd)
      echo "$(events_state) events $SNOTE" ;;
    *) echo "$(screen_state) screen $SNOTE" ;;
  esac
}
# state: what the session is doing, the word alone
state() { local w; w=$(state_why); echo "${w%% *}"; }
# events_state: the word the hook log's last line gives, with the screen where no hook fires
events_state() {
  case $(last_event) in
    UserPromptSubmit|PreToolUse|PostToolUse|Approved|Denied)
      # an interrupt (Esc, Ctrl-C) fires no hook: once the turn is a few seconds old, a
      # finished-turn line at the bottom means it ended, so record that and say idle
      t=$(last_time); local now; now=$(date +%s)
      if [ $(( now - t )) -ge 5 ] && ! at_prompt && ended_twice "$t"; then
        echo "$(date +%s) Interrupted" >> "$EV"; idle_or_dialog
      else echo busy; fi ;;
    Permission)
      # answering by hand fires no hook until the tool finishes: dialog gone and turn over means
      # it was denied (idle); dialog gone and turn still going means it was approved (busy)
      if at_prompt; then echo permission
      elif ended_twice "$(last_time)"; then echo "$(date +%s) Interrupted" >> "$EV"; idle_or_dialog
      else echo busy; fi ;;
    Stop|SessionStart|Interrupted) idle_or_dialog ;;
    # claude still running after SessionEnd: /clear, which ends and restarts the session at once
    SessionEnd) echo busy ;;
  esac
}
# end_claude: from busy, a permission prompt or idle to claude gone. An interrupt fires no hook, so each wait reads the
# screen. Claude Code 2.1.296 runs a message queued during the turn as a new turn right after the interrupt, so a
# session still busy is interrupted again, three times in all; and /exit with an interrupted shell still running asks
# first, "Background work is running", where Enter on the highlighted "1. Exit and stop tasks" goes on.
# debt: those two behaviours and the dialog's wording were read from 2.1.296 screens; older versions aren't supported;
# upgrade: remote-session-state-redesign (one events journal, transcript markers)
end_claude() {
  local n i asked=""
  for n in 1 2 3; do
    case $(state) in
      idle|exited|missing) break ;;
      permission|dialog) tm send-keys -t "=$S:" Escape ;;
      *) tm send-keys -t "=$S:" C-c ;;
    esac
    # only a screen that shows the turn over records the interrupt; one that doesn't is interrupted again
    for i in $(seq 1 40); do [ "$(screen_state)" = idle ] && { echo "$(date +%s) Interrupted" >> "$EV"; break; }; sleep 0.25; done
    # a drained queued message starts its turn within a moment; its UserPromptSubmit makes state busy again
    sleep 2
  done
  [ "$(state)" = exited ] && return 0
  # a dialog left open (/help, a menu) would swallow the /exit
  dialog_open && { tm send-keys -t "=$S:" Escape; sleep 0.5; }
  exit_claude || return 1
  for i in $(seq 1 120); do
    sleep 0.25; [ "$(state)" = exited ] && return 0
    if [ -z "$asked" ] && pane | grep -q 'Background work is running' && pane | grep -qE '❯ *1\. Exit and stop tasks'; then
      tm send-keys -t "=$S:" Enter; asked=1
    fi
  done
  return 1
}
