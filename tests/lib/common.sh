# common.sh: the setup most offline tests in this folder repeated, sourced once:  . "$(dirname "$0")/lib/common.sh"
# It sits in lib/ so the runner's tests/*.sh glob does not take it for a test. Sourcing it zeroes pass and fail and
# defines ok() and bad(); the helpers below are opt-in, and a test calls the ones whose setup it shares.
#   rs_tmpdir [tmux]  t = a fresh real path; the EXIT trap removes it, and with `tmux` first ends the test's tmux server (rs_tmux_end) and unsets TMUX, so it never reaches an outer one; with `tmux` it also makes t/tmux and exports it as TMUX_TMPDIR (rs_tmux_dir)
#   rs_tmux_dir [dir] [--no-export]   the test's tmux socket folder (t/tmux), made and checked; exits 2 before any tmux command when it can't be used; every test that sets TMUX_TMPDIR uses it
#   rs_tmux_end [name]...   ends the test's own tmux server (default, or the named -L sockets) by socket path under t; the EXIT trap's way, in place of a bare `tmux kill-server`
#   rs_trust_stub     $HOME/.claude.json, which makes claude skip onboarding and trust $HOME/runs; HOME must be under $t
#   rs_fake_ssh       $t/bin/ssh, which runs the host-side script here (the last argument) instead of connecting
#   rs_summary        the closing "N passed, M failed" line, and the exit status
#   rs_claude_copy <cat|sleep|bash|bashcopy> <dest>...   each dest (a path ending in claude or a version, or the name a test needs) runs as the real program: tmux
#                     names a pane's program from the process, not from a script's name. cat and sleep are copied from the
#                     first of the system's, Homebrew's g<prog> (a Mac) and gnu<prog> (Ubuntu) that runs under the new name, and
#                     re-signed on macOS, which kills a copy of a signed binary until it is signed again. bash is linked: ps names
#                     the program by the link, which is all a test that reads ps needs (and what a Linux tmux reads too). On macOS
#                     tmux reads the kernel's name for the process (ps -o ucomm=), which a link leaves as bash, so a test that
#                     reads its panes through tmux (integration-reload.sh) uses bashcopy: a regular copy of the first of the PATH's
#                     bash, /opt/homebrew/bin/bash and /usr/local/bin/bash that runs under the new name, re-signed on macOS
#                     (a copy of Apple's /bin/bash may not run, so a Mac needs a Homebrew bash). Every dest is run-checked.
#                     Exits 2 when no copy runs.
#   rs_fake_claude <dest>                       (whatever is at dest is removed first, so a link is never written through) stdin becomes the executable script at dest; <dest> <copy> <script> writes the
#                     PATH wrapper that runs <script> under <copy> instead. What a fake prints and reads stays in each test.
#   rs_wait_file <path> [cap]                  wait for a file (or anything -e finds) to exist: polls every 0.1 s, about <cap> whole seconds (default 10), returns 0 as
#                     soon as it is there. On timeout it prints a FAIL line naming the file, counts it as a failure (bad) and returns 1.
#   rs_wait_pane [-L socket] <target> <regex> [cap]   the same for a tmux pane: waits until the pane's capture matches the grep -E
#                     regex. Give the target exact (=name:). It reads the pane with tmux -u, as the production calls do (without a UTF-8
#                     locale tmux writes a format's tab or non-ASCII as _; unit-wait.sh pins the flag as text). On timeout the FAIL line names the pattern and shows the last capture. Both
#                     helpers call bad themselves, so a caller adds no `|| bad`. In a background subshell or a $( ) the count stays in
#                     that subshell: poll there, or read the output and exit status.
# A test whose trap ends more servers, or whose summary or stub reads differently, keeps its own. The tmux and the fake's
# script stay in each test, since each fakes something different.
pass=0 fail=0
ok()  { pass=$((pass + 1)); echo "  ok    $*"; }
bad() { fail=$((fail + 1)); echo "  FAIL  $*"; }

# rs_tmux_dir [dir] [--no-export]: the test's own tmux socket folder, $t/tmux by default. It makes the folder, checks it holds a
# folder it can write, exports it as TMUX_TMPDIR and unsets TMUX; with --no-export it only makes and checks it (a second folder a
# test uses by an inline TMUX_TMPDIR=<dir> prefix). On any failure it prints why and exits 2 before the test runs a tmux command:
# tmux uses /tmp/tmux-<uid>, the default server's socket, when TMUX_TMPDIR can't be used, so a bare tmux command that went on
# would reach every session the caller runs, a release run's included (0.5.7, a full disk, 2026-11-14).
rs_tmux_dir() {
  local d=${1:-${t:-}/tmux} export_it=1
  [ "${2:-}" != --no-export ] || export_it=""
  [ -n "${t:-}" ] || { echo "rs_tmux_dir: no \$t: call rs_tmpdir first"; exit 2; }
  case $d in "$t"/*) ;; *) echo "rs_tmux_dir: TMUX_TMPDIR $d is not under the test's temp dir $t"; exit 2 ;; esac
  { mkdir -p "$d" 2>/dev/null && [ -d "$d" ] && [ -w "$d" ] && [ -x "$d" ]; } || { echo "rs_tmux_dir: TMUX_TMPDIR $d can't be made or written (disk full or read-only?); stopping before any tmux command"; exit 2; }
  [ $(( ${#d} + 24 )) -le 104 ] || { echo "rs_tmux_dir: TMUX_TMPDIR $d is too long for a tmux socket path"; exit 2; }
  # the caller's own routing goes too: a session that runs the tests from inside tmux can have REMOTE_SESSION_TMUX_SOCKET (and _HOST, _RUNS,
  # _MODEL, RS_EVENTS, TMUX_PANE) in its environment, and bin/remote-session reads them, so a test run there started its sessions on the
  # caller's tmux server while it looked on its own. A test that wants one sets it after this call (unit-tests-drop-caller-socket.sh).
  # --no-export leaves everything as it is.
  if [ -n "$export_it" ]; then
    local v; for v in $(compgen -e | grep -E '^(REMOTE_SESSION_|RS_EVENTS$|RS_STATUS$)'); do unset "$v"; done
    unset TMUX TMUX_PANE; export TMUX_TMPDIR=$d
  fi
}

# rs_tmux_end [socket name]...: ends the test's own tmux servers, the default one or the named (-L) ones, and only those: it names
# each socket by path (-S $TMUX_TMPDIR/tmux-<uid>/<name>), which tmux never replaces by another, and only when that is a socket
# under $t. A bare `tmux kill-server` follows TMUX_TMPDIR, and tmux uses /tmp/tmux-<uid> (the host's own sockets) when that folder
# can't be used. Tests' EXIT traps call it.
rs_tmux_end() {
  local n s
  [ -n "${t:-}" ] && [ -n "${TMUX_TMPDIR:-}" ] || return 0
  for n in "${@:-default}"; do
    s=$TMUX_TMPDIR/tmux-$(id -u)/$n
    case $s in "$t"/*) [ -S "$s" ] && tmux -S "$s" kill-server 2>/dev/null ;; esac
  done
  return 0
}

rs_tmpdir() {
  t=$(cd "$(mktemp -d)" && pwd -P)
  # an empty t would make the trap's rm -rf and kill-server reach past the test's own
  [ -n "$t" ] && [ -d "$t" ] || { echo "rs_tmpdir: mktemp -d made no directory"; exit 2; }
  # tmux follows $TMUX before $TMUX_TMPDIR: a test run inside a tmux session (a release run's) would kill that server
  if [ "${1:-}" = tmux ]; then
    unset TMUX
    trap 'rs_tmux_end; rm -rf "$t"' EXIT
    rs_tmux_dir   # t/tmux, made and checked, before any tmux command
  else
    trap 'rm -rf "$t"' EXIT
  fi
}

rs_trust_stub() {
  # never the real ~/.claude.json: only a HOME inside the test's temp dir
  case ${HOME:-} in "${t:-/nonexistent}"/*) ;; *) echo "rs_trust_stub: HOME ($HOME) is not under the test's temp dir"; exit 2 ;; esac
  cat > "$HOME/.claude.json" <<JSON
{"hasCompletedOnboarding": true, "projects": {"$HOME/runs": {"hasTrustDialogAccepted": true}}}
JSON
}

rs_fake_ssh() {
  mkdir -p "$t/bin"
  rm -f "$t/bin/ssh"   # never write through a link: a link to the real ssh would overwrite it
  cat > "$t/bin/ssh" <<'EOS'
#!/usr/bin/env bash
exec bash -c "${@: -1}"
EOS
  chmod +x "$t/bin/ssh"
}

# rs_wait_file <path> [cap]: see the header
rs_wait_file() {
  local f=${1:-} cap=${2:-10} i
  [ -n "$f" ] || { echo "rs_wait_file: usage: rs_wait_file <path> [cap]"; exit 2; }
  for ((i = 0; i < cap * 10; i++)); do [ -e "$f" ] && return 0; sleep 0.1; done   # poll
  [ -e "$f" ] && return 0
  bad "rs_wait_file: $f did not appear within ${cap}s"
  return 1
}
# rs_wait_pane [-L socket] <target> <regex> [cap]: see the header
rs_wait_pane() {
  local sock=() target regex cap i cur=
  if [ "${1:-}" = -L ]; then sock=(-L "${2:-}"); shift 2; fi
  target=${1:-} regex=${2:-} cap=${3:-10}
  [ -n "$target" ] && [ -n "$regex" ] || { echo "rs_wait_pane: usage: rs_wait_pane [-L socket] <target> <regex> [cap]"; exit 2; }
  for ((i = 0; i < cap * 10; i++)); do
    cur=$(tmux -u ${sock[@]+"${sock[@]}"} capture-pane -p -t "$target" 2>/dev/null)
    grep -qE -e "$regex" <<<"$cur" && return 0
    sleep 0.1   # poll
  done
  cur=$(tmux -u ${sock[@]+"${sock[@]}"} capture-pane -p -t "$target" 2>/dev/null)
  grep -qE -e "$regex" <<<"$cur" && return 0
  bad "rs_wait_pane: $target never showed /$regex/ within ${cap}s; last capture: $(printf '%s' "$cur" | tr '\n' '|' | cut -c1-300)"
  return 1
}
# _rs_runs <prog> <path>: the program at path runs under its new name
_rs_runs() {
  case $1 in
    cat)   [ "$(echo x | "$2" 2>/dev/null)" = x ] ;;
    sleep) { ( "$2" 0 ); } 2>/dev/null ;;
    bash|bashcopy) "$2" -c : 2>/dev/null ;;
  esac
}
# rs_claude_copy <cat|sleep|bash|bashcopy> <dest>...: see the header
rs_claude_copy() {
  local prog=${1:-} d first c real cands
  [ -n "$prog" ] && [ $# -ge 2 ] || { echo "rs_claude_copy: usage: rs_claude_copy <cat|sleep|bash|bashcopy> <dest>..."; exit 2; }
  shift
  case $prog in
    cat|sleep) cands=("$(command -v "$prog")" "$(command -v "g$prog" 2>/dev/null)" "$(command -v "gnu$prog" 2>/dev/null)") ;;
    bash) cands=("$(command -v bash)") ;;
    bashcopy) cands=("$(command -v bash)" /opt/homebrew/bin/bash /usr/local/bin/bash) ;;
    *) echo "rs_claude_copy: no such program: $prog"; exit 2 ;;
  esac
  first=$1
  mkdir -p "$(dirname "$first")"
  for c in "${cands[@]}"; do
    [ -n "$c" ] && [ -x "$c" ] || continue
    real="$(cd "$(dirname "$c")" && pwd -P)/$(basename "$c")"
    rm -f "$first"
    if [ "$prog" = bash ]; then ln -sf "$real" "$first"; else cp "$real" "$first" 2>/dev/null || continue; fi
    { [ "$prog" = bash ] || [ "$(uname)" != Darwin ] || codesign --force -s - "$first" >/dev/null 2>&1; }
    _rs_runs "$prog" "$first" && break
    rm -f "$first"
  done
  [ -x "$first" ] || { echo "no copy of ${prog%copy} runs here (on a Mac: brew install coreutils; bashcopy needs a Homebrew bash)"; exit 2; }
  shift
  for d in "$@"; do
    mkdir -p "$(dirname "$d")"
    rm -f "$d"
    if [ "$prog" = bash ]; then ln -sf "$(readlink "$first")" "$d"; else cp "$first" "$d"; [ "$(uname)" != Darwin ] || codesign --force -s - "$d" >/dev/null 2>&1; fi
    _rs_runs "$prog" "$d" || { echo "rs_claude_copy: the copy at $d does not run"; exit 2; }
  done
}

# rs_fake_claude <dest> [<copy> <script>]: see the header
rs_fake_claude() {
  local dest=${1:-}
  [ -n "$dest" ] || { echo "rs_fake_claude: usage: rs_fake_claude <dest> [<copy> <script>]"; exit 2; }
  mkdir -p "$(dirname "$dest")"
  rm -f "$dest"   # never write through a link (symbolic or hard): a link to the real claude would overwrite it (2026-11-17)
  if [ $# -ge 3 ]; then printf '#!/usr/bin/env bash\nexec %q %q "$@"\n' "$2" "$3" > "$dest"; else cat > "$dest"; fi
  chmod +x "$dest"
}

rs_summary() {
  echo
  echo "$pass passed, $fail failed"
  [ "$fail" = 0 ]
}
