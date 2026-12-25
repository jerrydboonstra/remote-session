#!/usr/bin/env bash
# integration-send-canary.sh: text given to `send`, or to `start` as its opening prompt, reaches the session and stays out of every
# other place: no process's arguments (ssh's, tmux's and the agent's included), no tmux paste buffer, not remote-session's own stdout
# or stderr, not the agent's or the tmux session's environment, and no file under the home, state or temp folders. A made-up word
# stands for the text, always on stdin (`-`): as an argument it would be in the caller's own command line, which is the shell's doing.
# Allowed by design, so not checked for or not a fault: the pane shows the text; `stop` saves the last screen to <name>.last-screen
# when claude didn't exit by itself; the agent's own transcript keeps its prompts (here, the fakes' own records); .asked, .draft and
# .turn hold a fingerprint, never the text; a cloud session gets its text as an argument (claude -p), which is out of scope here.
# A fake claude and the fake codex of the other Codex tests, a throwaway tmux server, a fake ssh that runs the host script here.
# Offline, Linux or a Mac. Usage: tests/integration-send-canary.sh
# shellcheck disable=SC1091  # the two helpers sourced below are linted as their own files
# shellcheck disable=SC2015  # "cond && ok || bad": ok only echoes and counts, so bad never runs after it
# shellcheck disable=SC2016  # the fake tmux and ssh bodies must stay literal
# shellcheck disable=SC2154  # t, state, rc and out are set by the sourced helpers
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
real_tmux=$(command -v tmux)
export REMOTE_SESSION_HOST=fake-host TMPDIR=$t/tmpdir
mkdir -p "$TMPDIR" "$HOME/runs/run" "$state"
rs_trust_stub
echo "9.9.9 (fake)" > "$state/live-passed-version"

# every argument list ssh and tmux are given is logged: a sampler can miss a process that lives a few milliseconds
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> %q\nexec %q "$@"\n' "$t/tmux-argv" "$real_tmux" > "$t/bin/tmux"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> %q\nexec bash -c "${@: -1}"\n' "$t/ssh-argv" > "$t/bin/ssh"
chmod +x "$t/bin/tmux" "$t/bin/ssh"

# the fake claude keeps its arguments and environment, apart from the record of what it received. It draws an empty prompt box,
# and for a line it reads: records it, shows it above the box, and runs the installed hook as Claude Code does (the prompt event,
# then the turn's end). /exit ends it, unless $t/stubborn is there
rs_claude_copy bashcopy "$t/real/claude"
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake-claude.sh"
{ printf 'T=%q\n' "$t"; cat <<'EOS'; } > "$t/fake-claude.sh"
[ "${1:-}" != --version ] || { echo "9.9.9 (fake)"; exit 0; }
name=${RS_EVENTS##*/}; name=${name%.events}
printf '%s\n' "$@" > "$T/argv.$name"
env > "$T/env.$name"
trap '' INT
hook() { printf '%s' "$2" | "$HOME/.local/state/remote-session/reply-hook.sh" "$1"; }
bar=────────────────────────────────────────
draw() { printf '\033[2J\033[H%s\n%s\n❯ \n%s\n  ⏸ manual mode on\n' "$1" "$bar" "$bar"; }
hook SessionStart '{"source":"startup"}'
draw ""
while IFS= read -r line; do
  if [ "$line" = /exit ]; then [ -e "$T/stubborn" ] && continue; exit 0; fi
  printf '%s\n' "$line" >> "$T/got.$name"
  draw "> $line"
  hook UserPromptSubmit "{\"prompt\":\"$line\"}"
  hook Stop '{"last_assistant_message":"ok"}'
done
EOS
# the Codex tests' fake codex, behind a wrapper that keeps its environment too
{ printf 'env > %q\n' "$t/env.c3"; cat "$t/runtime/fake.sh"; } > "$t/runtime/fake-env.sh"
mv "$t/runtime/fake-env.sh" "$t/runtime/fake.sh"

# sample <word>: every process's arguments, every 0.05s, into ps-hits where one holds the word; the word reaches no argument here
sample() {
  : > "$t/ps-hits"
  ( while :; do
      snap=$(ps -A -ww -o args=)
      if [[ $snap == *"$1"* ]]; then while IFS= read -r l; do [[ $l != *"$1"* ]] || printf '%s\n' "$l"; done <<<"$snap" >> "$t/ps-hits"; fi
      sleep 0.05   # hold: a sampler's interval, nothing to poll for
    done ) & sampler=$!
}
sampled() {
  sleep 0.3   # hold: a last sampler round after the text arrived
  kill "$sampler" 2>/dev/null; wait "$sampler" 2>/dev/null
}
# word <case>: a made-up word, in no token's format
word() { echo "plumbago-$1-otter-$$-$RANDOM$RANDOM"; }
# holders <word>: every file under the test's folder (home, state and temp folders among them) that holds the word, less the
# fakes' own records of what they received and the records checked by name (argument logs, environments, ps-hits)
holders() {
  find "$t" -type f -exec grep -lF -e "$1" {} + 2>/dev/null |
    grep -vE "^$t/(got\.[a-z0-9-]+|log/c3/(keys|paste|message|messages\.json)|argv\.[a-z0-9-]+|env\.[a-z0-9-]+|ps-hits|tmux-argv|ssh-argv)$"
}
# clean_everywhere <label> <name> <word>: the checks of a text that has reached session <name>; $out is the command's stdout and stderr
clean_everywhere() {
  local label=$1 n=$2 w=$3 f hit bufs own=argv.$2
  [ "$n" != c3 ] || own=log/c3/argv   # the fake codex's record of its arguments
  [ ! -s "$t/ps-hits" ] && ok "$label: in no process's arguments" || bad "$label: the text is in a process's arguments: $(head -1 "$t/ps-hits")"
  for f in tmux-argv ssh-argv "$own"; do
    [ -s "$t/$f" ] || { bad "$label: no argument log $f"; continue; }
    hit=$(grep -m1 -F -e "$w" "$t/$f") && bad "$label: the text is an argument, logged in $f: ${hit:0:120}" || ok "$label: not an argument in $f"
  done
  bufs=$("$real_tmux" -u list-buffers 2>&1)
  [ -z "$bufs" ] && ok "$label: no tmux paste buffer is left" || bad "$label: a tmux paste buffer is left: ${bufs:0:120}"
  [[ $out != *"$w"* ]] && ok "$label: not in remote-session's stdout or stderr" || bad "$label: the text is in remote-session's stdout or stderr: $out"
  if [ -s "$t/env.$n" ]; then
    ! grep -qF -e "$w" "$t/env.$n" && ok "$label: not in the agent's environment" || bad "$label: the text is in the agent's environment ($t/env.$n)"
  else bad "$label: the fake agent recorded no environment"; fi
  hit=$({ "$real_tmux" show-environment -g; "$real_tmux" show-environment -t "=rs-$n"; } 2>&1)
  [[ $hit == *PATH=* && $hit != *"$w"* ]] && ok "$label: not in the tmux session's environment" || bad "$label: the text is in the tmux environment, or it can't be read"
  hit=$(holders "$w")
  [ -z "$hit" ] && ok "$label: no file holds it" || bad "$label: a file holds the text: $hit"
}
# pending_gone <label> <name>: <name>.pending holds the text only until the session takes it
pending_gone() {
  local i
  for ((i = 0; i < 50; i++)); do [ -e "$state/$2.pending" ] || break; sleep 0.1; done   # poll
  [ ! -e "$state/$2.pending" ] && ok "$1: $2.pending is gone" || bad "$1: $state/$2.pending is left behind"
}
received() { [ "$(cat "$2" 2>/dev/null)" = "$3" ] && ok "$1: the session received the text" || bad "$1: the session got '$(cat "$2" 2>/dev/null)': $out"; }

echo "== the sampler sees a word that is in an argument"
w=$(word probe); sample "$w"; bash -c 'sleep 0.5; :' probe "$w"; sampled
[ -s "$t/ps-hits" ] && ok "the sampler caught it" || bad "the sampler missed a word held in an argument for 0.5s"

echo "== 1: send"
rs start c1 run --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
w1=$(word send); : > "$t/tmux-argv"; : > "$t/ssh-argv"
sample "$w1"; rs send c1 - < <(printf '%s\n' "$w1"); rs_wait_file "$t/got.c1" 10; sampled
[ "$rc" = 0 ] && ok "send: exit 0" || bad "send: exit $rc: $out"
[ -s "$t/ssh-argv" ] && ok "send: it went over ssh" || bad "send: the fake ssh was not used"
received send "$t/got.c1" "$w1"
pending_gone send c1
clean_everywhere send c1 "$w1"

echo "== 2: start with an opening prompt"
w2=$(word start); : > "$t/tmux-argv"; : > "$t/ssh-argv"
sample "$w2"; rs start c2 run --mode default --no-remote-control - < <(printf '%s\n' "$w2"); rs_wait_file "$t/got.c2" 10; sampled
[ "$rc" = 0 ] && ok "start with a prompt: exit 0" || bad "start with a prompt: exit $rc: $out"
received start "$t/got.c2" "$w2"
pending_gone start c2
clean_everywhere start c2 "$w2"
stopped c2

echo "== 3: send to a Codex session"
started c3
mkdir -p "$t/control"
echo '{"kind": "send-ready", "nonce": 1}' > "$t/control/c3.json"
for ((i = 0; i < 50; i++)); do cmp -s "$t/control/c3.json" "$t/log/c3/control-applied" && break; sleep 0.1; done   # poll
w3=$(word codex); : > "$t/tmux-argv"; : > "$t/ssh-argv"
sample "$w3"; rs send c3 - < <(printf '%s\n' "$w3"); rs_wait_file "$t/log/c3/message" 10; sampled
[ "$rc" = 0 ] && ok "codex send: exit 0" || bad "codex send: exit $rc: $out"
received "codex send" "$t/log/c3/message" "$w3"
clean_everywhere "codex send" c3 "$w3"
stopped c3

echo "== 4: stop after a send, claude ignoring /exit: only the saved last screen may hold the text"
touch "$t/stubborn"
# what a send whose Enter was lost leaves behind: the send above took its own .pending away, so without this stop has none to remove
printf %s "$w1" > "$state/c1.pending"
rs stop c1
[ "$rc" = 0 ] && grep -qF "claude didn't exit; killed" <<<"$out" && ok "stop killed it" || bad "stop: exit $rc: $out"
[[ $out != *"$w1"* ]] && ok "stop: not in its stdout or stderr" || bad "stop printed the text: $out"
left=$(ls "$state"/c1.{pending,asked,turn,reply,draft,rc} 2>/dev/null)
[ -z "$left" ] && ok "stop: .pending and the message records are gone" || bad "stop left: $left"
[ "$(holders "$w1")" = "$state/c1.last-screen" ] && ok "stop: only c1.last-screen holds the text" || bad "stop: the text is in: $(holders "$w1" | tr '\n' ' ')(wanted $state/c1.last-screen alone)"
rm -f "$t/stubborn"

echo "== 4 again, claude exiting by itself: no file holds the text"
rs start c4 run --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
w4=$(word exit); rs send c4 - < <(printf '%s\n' "$w4"); rs_wait_file "$t/got.c4" 10
received send "$t/got.c4" "$w4"
rs stop c4
[ "$rc" = 0 ] && grep -qF "claude exited" <<<"$out" && [[ $out != *"$w4"* ]] && ok "stop: claude exited, nothing of the text printed" || bad "stop: exit $rc: $out"
[ -z "$(holders "$w4")" ] && ok "stop: no file holds it" || bad "stop: a file holds the text: $(holders "$w4" | tr '\n' ' ')"
rs_summary
