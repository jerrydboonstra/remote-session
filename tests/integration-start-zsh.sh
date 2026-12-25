#!/usr/bin/env bash
# integration-start-zsh.sh: `start` works when the tmux server's default shell is zsh. The pane's first step unsets the
# variables that describe the call that started the server (CLAUDECODE, CLAUDE_*, ANTHROPIC_*, REMOTE_SESSION_HOST/_RUNS).
# With nothing to unset, a bare `unset` makes zsh print "unset:1: not enough arguments" in the pane (and fail the step);
# with several set, every name must go, as in bash. The marker `unset $(env | awk` in a pane's start command is how on_default
# and pick tell a session remote-session started: a pane started by the release before this one carries the old scrub
# text, a new one carries the current text, and both must be found. A fake claude records its environment in a throwaway
# tmux server (TMUX_TMPDIR, its own HOME) and a fake ssh runs the host-side script here. The zsh cases need zsh on the
# runner: without it they print a SKIP line and the test exits 2 (a skip), never a pass.
# Runs offline. Usage: tests/integration-start-zsh.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
RS=$here/remote-session
t=$(cd "$(mktemp -d)" && pwd -P); trap 'cd /; rs_tmux_end; rm -rf "$t"' EXIT
# rs_tmux_dir first: it drops a caller's REMOTE_SESSION_* settings, so the ones this test needs are set after it
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET
rs_tmux_dir; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_fake_ssh
# a fake claude: records its environment, logs SessionStart and draws a prompt and a mode line
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  *) env > "$t/env.out"
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
chmod +x "$t/bin/claude"
rs() { "$RS" "$@" 2>&1; }
# server <shell> [VAR=value]...: a fresh tmux server whose default shell is <shell>, started in an empty environment (PATH,
# HOME and TMUX_TMPDIR only) plus the given variables, so a caller that holds CLAUDE_* or ANTHROPIC_* names of its own (this
# test run from a Claude Code shell, say) cannot give the scrub something to unset. It checks that the default shell took
# and that the server holds no name the scrub drops except the given ones; a server that fails either is a failed case.
server() {
  local sh=$1 v; shift
  rs_tmux_end; rm -f "$t/env.out"
  env -i PATH="$PATH" HOME="$HOME" TMUX_TMPDIR="$TMUX_TMPDIR" "$@" tmux -f /dev/null new-session -d -s keeper "sleep 600"
  tmux set-option -g default-shell "$sh"
  [ "$(tmux show-options -gv default-shell)" = "$sh" ] || { echo "the server's default-shell is not $sh"; return 1; }
  v=$(tmux show-environment -g | grep -E '^(CLAUDECODE|CLAUDE_[A-Za-z0-9_]*|ANTHROPIC_[A-Za-z0-9_]*|REMOTE_SESSION_(HOST|RUNS))=' | cut -d= -f1 | sort | paste -sd, -)
  want=$(printf '%s\n' "$@" | cut -d= -f1 | sort | paste -sd, -)
  [ "$v" = "$want" ] || { echo "the server holds '$v', want '$want'"; return 1; }
}
# run_case <label> <shell> [VAR=value]...: start a session on a server with <shell> and the given variables; it must
# start, with no scrub error in the pane, and none of the given variables may reach it
# leaks <VAR=value>...: which of the variables the server was started with are in the session's environment
leaks() { local a n out=""; for a in "$@"; do n=${a%%=*}; grep -q "^$n=" "$t/env.out" 2>/dev/null && out+="${out:+,}$n"; done; echo "$out"; }
run_case() {
  local label=$1 sh=$2 why; shift 2
  why=$(server "$sh" "$@") || { bad "$label: $why"; return; }
  out=$(rs start zs run --mode default --no-remote-control); rc=$?
  local got err; got=$(leaks "$@")
  # zsh prints "unset:1: not enough arguments" in the pane for a bare unset, and the pane's next step runs on regardless
  err=$(tmux capture-pane -p -S - -t "=rs-zs:" 2>/dev/null | grep -E 'not enough arguments|unset:' | head -1)
  if [ "$rc" = 0 ] && [ -f "$t/env.out" ] && [ -z "$got" ] && [ -z "$err" ]; then ok "$label: started, no scrub error in the pane, and none of the scrubbed variables reached the session"
  else bad "$label: exit $rc, leaked '${got}' (want none), pane error '${err}' (want none), env recorded: $([ -f "$t/env.out" ] && echo yes || echo no): $out"; fi
  rs stop zs >/dev/null 2>&1
}

echo "== bash as the server's default shell (a control: it passed before the fix)"
run_case "bash, no variable to unset" /bin/bash
run_case "bash, two variables set" /bin/bash CLAUDECODE=1 ANTHROPIC_API_KEY=x

echo "== the marker on_default and pick read, in the old and the new scrub text"
old='unset $(env | awk -F= '"'"'/^(CLAUDECODE|CLAUDE_[A-Za-z0-9_]*|ANTHROPIC_[A-Za-z0-9_]*|REMOTE_SESSION_(HOST|RUNS))=/ {print $1}'"'"'); exec sleep 600'
rs_tmux_end; tmux -f /dev/null new-session -d -s rs-oldform "$old"
# the scrub text the script builds now, taken from the host files (it is the host's half) and run as a pane start command
. "$(dirname "$0")/lib/host-body.sh"
# a file, not . /dev/stdin: bash 3.2 sources only what is already in the pipe, so a slow writer left $new empty
rs_host_text "$(dirname "$0")/.." | sed -n '/^scrub=/p' > "$t/scrub.sh"
new=$(bash -c 'RS_SOURCE_ONLY=1; . "$1"; printf "%s" "$scrub"' _ "$t/scrub.sh")
tmux new-session -d -s rs-newform "${new}exec sleep 600"
for s in rs-oldform rs-newform; do
  tmux list-panes -a -F '#{session_name} #{pane_start_command}' | awk -v s="$s" '$1 == s' | grep -qF 'unset $(env | awk' \
    && ok "$s: on_default's marker text is in the pane's start command" || bad "$s: the marker text 'unset \$(env | awk' is not in the start command"
done

if ! command -v zsh >/dev/null 2>&1; then
  echo "  SKIP  no zsh on this runner: the zsh cases did not run (a skip, not a pass)"
  rs_summary || exit 1; exit 2
fi
zsh=$(command -v zsh)
# the scrub step on its own, as the last command, in an environment holding nothing it drops: its exit status is the unset's
new_step=${new%; }
echo "== the scrub step alone exits 0 in each shell when there is nothing to drop"
for sh in /bin/bash "$zsh"; do
  out=$(env -i PATH=/usr/bin:/bin "$sh" -c "$new_step" 2>&1); rc=$?
  [ "$rc" = 0 ] && [ -z "$out" ] && ok "$(basename "$sh"): the scrub step exits 0 and prints nothing" || bad "$(basename "$sh"): the scrub step exit $rc, printed '$out'"
done
echo "== zsh as the server's default shell"
run_case "zsh, no variable to unset" "$zsh"
run_case "zsh, two variables set" "$zsh" CLAUDECODE=1 ANTHROPIC_API_KEY=x
run_case "zsh, three variables set, one of them REMOTE_SESSION_RUNS" "$zsh" CLAUDECODE=1 CLAUDE_CODE_ENTRYPOINT=cli REMOTE_SESSION_HOST=h REMOTE_SESSION_RUNS=/x

rs_summary
