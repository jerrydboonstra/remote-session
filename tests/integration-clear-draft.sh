#!/usr/bin/env bash
# integration-clear-draft.sh: `remote-session clear <name> --older-than <seconds>` empties a stale draft from the prompt box and
# never waits. A draft first seen less than <seconds> ago, or changed since it was first seen, stays (draft too new, exit 6, at
# once); an old one is emptied (cleared <n> characters, exit 0); an empty box says nothing to clear; a busy session is left
# alone with idle's word and code; the draft's text is never printed; capabilities lists clear and clear-save. --save F writes
# the draft, exactly, to F (mode 600) on the caller, locally and over the shared fake ssh, on every end once the host has sent it
# (a failed or interrupted clear included); before that no F is written; the draft reaches neither stdout nor stderr. With
# --save a pasted block's placeholder, or a box whose top is off screen, is left untouched. A fake claude (a bash script
# under claude's name) draws a box holding a draft, and a trap on Ctrl-C redraws the box empty, as Claude Code does. The
# first-seen time is moved back by rewriting <name>.draft, so the test waits for nothing. In a throwaway tmux server in
# local mode. Runs offline, on Linux or a Mac. Usage: tests/integration-clear-draft.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_TMUX_SOCKET XDG_CONFIG_HOME; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# the pane's program must read as "claude" (a script would read as bash): the fake runs under a copy of bash named claude
# (see rs_claude_copy). It logs SessionStart, draws a box whose text depends on the folder (drafted and sticky: a draft;
# others: none), and on Ctrl-C redraws the box empty and logs it to cleared.<dir>, except sticky, which ignores Ctrl-C.
# It quits on /exit, logging SessionEnd, so a stop doesn't sit out its wait for claude to leave; only deaf ignores /exit.
rs_claude_copy bashcopy "$t/real/claude"
rs_fake_claude "$t/bin/claude" "$t/real/claude" "$t/fake-claude.sh"
export CLEARED_DIR=$t
cat > "$t/fake-claude.sh" <<'EOS'
case "${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
# bash 3.2 (a Mac's /bin/bash) takes read -t in whole seconds only, and refuses 0.1 or 0.2 outright
T1=0.1 T2=0.2; [ "${BASH_VERSINFO[0]}" -ge 4 ] || T1=1 T2=1
echo "$(date +%s) SessionStart" >> "$RS_EVENTS"
d=$(basename "$PWD"); b=$(printf '─%.0s' $(seq 1 40))
case "$d" in pasted) box="❯ [Pasted text #1 +40 lines]" ;; midpaste) box="❯ look at [Pasted text #2 +9 lines] please" ;; drafted|sticky|permission|dialog|limit|dead|changing|popsdialog|vanishes|raced) box="❯ half typed words" ;; unicode) box="❯ café ✓" ;; twoline) box=$'❯ first line\n  second line' ;; *) box="❯ " ;; esac
draw() { printf '\033[2J\033[H%s\n%s\n%s\n  ⏸ manual mode on\n' "$b" "$1" "$b"; }
case "$d" in
  dialog) printf '\033[2J\033[H%s\n%s\n%s\n Esc to cancel\n' "$b" "$box" "$b" ;;
  limit) printf '\033[2J\033[H  Usage limit reached · limit resets 5pm\n\n%s\n%s\n%s\n  ⏸ manual mode on\n' "$b" "$box" "$b" ;;
  tall) printf '\033[2J\033[H❯ earlier prompt\n%s\n  more of a long draft\n  its end\n%s\n  ⏸ manual mode on\n' "$b" "$b" ;;
  toponly) printf '\033[2J\033[H❯ earlier prompt\n  more of a long draft\n  its end\n%s\n  ⏸ manual mode on\n' "$b" ;;
  *) draw "$box" ;;
esac
# on_int: what a Ctrl-C does to the box. Most folders empty it; the others make one of clear's later ends happen
on_int() {
  echo x >> "$CLEARED_DIR/cleared.$d"
  case "$d" in
    changing) rmdir "$CLEARED_DIR/gone2" 2>/dev/null; draw "❯ other words" ;;   # the draft changes under clear (and a --save folder, if one is set up, goes)
    popsdialog) printf '\033[2J\033[H%s\n%s\n%s\n Esc to cancel\n' "$b" "$box" "$b" ;;   # a dialog opens over the same draft
    vanishes) rm -rf "$CLEARED_DIR/gone"; draw "❯ " ;;                       # the --save folder goes away
    raced) echo someone-else > "$CLEARED_DIR/raced.out"; draw "❯ " ;;        # the --save file appears first
    *) draw "❯ " ;;
  esac
}
if [ "$d" = sticky ]; then trap '' INT; else trap on_int INT; fi
while :; do
  # the permission case shows its prompt when the test asks, since a start waits for a session that is not at one
  if [ "$d" = permission ] && [ -e "$CLEARED_DIR/perm.$d" ] && [ -z "${shown:-}" ]; then shown=1
    echo "$(date +%s) Permission" >> "$RS_EVENTS"
    printf '\033[2J\033[H%s\n%s\n%s\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n Esc to cancel\n' "$b" "$box" "$b"
  fi
  # hold: reads what is typed, so the fake stays up until a line ends in /exit
  if [ "$d" = deaf ]; then sleep 0.2
  elif read -r -t "$T2" line && [[ $line == */exit ]]; then echo "$(date +%s) SessionEnd" >> "$RS_EVENTS"; exit
  fi
done
EOS
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
st=$HOME/.local/state/remote-session
busy() { echo "$(date +%s) PreToolUse" >> "$st/$1.events"; }
# age <name> <seconds>: the draft was first seen that long ago (the record keeps its hash and its submit count)
age() { local h hs; read -r h _ hs < "$st/$1.draft"; printf '%s %s %s\n' "$h" "$(( $(date +%s) - $2 ))" "$hs" > "$st/$1.draft"; }

echo "== capabilities and usage"
rs capabilities
grep -qx clear <<<"$out" && ok "capabilities lists clear" || bad "capabilities: $out"
rs clear nosuch
[ "$rc" = 64 ] && ok "clear with no --older-than is a usage error (64)" || bad "usage: exit $rc: $out"
rs clear nosuch --older-than soon
[ "$rc" = 64 ] && grep -q 'whole number' <<<"$out" && ok "a non-number is refused (64) before any session is looked at" || bad "non-number: exit $rc: $out"

echo "== a draft first seen just now stays, and the answer is at once"
rs start drafted drafted --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && grep -qE '^draft too new \([0-9]+s\)$' <<<"$out" && ! grep -q 'half typed' <<<"$out" && ok "too new: exit 6, 'draft too new (<age>s)', the draft not printed" || bad "too new: exit $rc: $out"
rs screen drafted
grep -q 'half typed words' <<<"$out" && ok "the draft is still in the box" || bad "screen: $out"
[ ! -e "$t/cleared.drafted" ] && ok "no key was sent" || bad "Ctrl-C reached the session"
[ "$(stat -c %a "$st/drafted.draft" 2>/dev/null || stat -f %Lp "$st/drafted.draft")" = 600 ] && ! grep -q 'half typed' "$st/drafted.draft" && ok "the record holds a hash and a time, mode 600, never the text" || bad "record: $(cat "$st/drafted.draft")"

echo "== a draft that changed since it was first seen restarts the clock"
age drafted 100
printf '%s %s\n' "0000000000000000000000000000000000000000000000000000000000000000" "$(( $(date +%s) - 100 ))" > "$st/drafted.draft"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && [ ! -e "$t/cleared.drafted" ] && ok "a record for a different draft is not the age of this one" || bad "changed: exit $rc: $out"

echo "== a draft first seen long enough ago is emptied"
age drafted 100
rs clear drafted --older-than 5
[ "$rc" = 0 ] && [ "$out" = "cleared 16 characters" ] && ! grep -q 'half typed' <<<"$out" && ok "cleared 16 characters, exit 0, the draft not printed" || bad "clear: exit $rc: $out"
rs screen drafted
! grep -q 'half typed words' <<<"$out" && ok "the box is empty" || bad "screen: $out"
[ ! -e "$st/drafted.draft" ] && ok "the first-seen record is gone" || bad "record left: $(cat "$st/drafted.draft")"
rs clear drafted --older-than 5
[ "$rc" = 0 ] && [ "$out" = "nothing to clear" ] && ok "an empty box: nothing to clear, exit 0" || bad "empty: exit $rc: $out"

echo "== Unicode draft counts are characters in the default and C locales"
count_cases=(default C)
# Prefer an additional real GNU wc case where available: its -m count depends on the locale.
# On uutils wc, only C-gnu reproduces clear's locale-dependent count.
count_wc=$(command -v gnuwc || command -v gwc || true)
if [ -n "$count_wc" ]; then
  mkdir -p "$t/count-gnu"; ln -s "$count_wc" "$t/count-gnu/wc"
  count_cases+=(C-gnu)
else
  echo "  skip  C-gnu Unicode clear: neither gnuwc nor gwc is installed"
fi > "$t/count-selection.log"
cat "$t/count-selection.log"
if [ -z "$count_wc" ]; then
  grep -qF 'skip  C-gnu Unicode clear:' "$t/count-selection.log" \
    || bad 'C-gnu Unicode clear was skipped without a visible message'
fi
for count_locale in "${count_cases[@]}"; do
  rs start unicode unicode --mode default --no-remote-control
  [ "$rc" = 0 ] && ok "$count_locale Unicode start" || bad "$count_locale Unicode start: exit $rc: $out"
  case $count_locale in
    C) LC_ALL=C rs clear unicode --older-than 0 ;;
    C-gnu) PATH="$t/count-gnu:$PATH" LC_ALL=C rs clear unicode --older-than 0 ;;
    *) rs clear unicode --older-than 0 ;;
  esac
  [ "$rc" = 0 ] && [ "$out" = "cleared 6 characters" ] && ! grep -qF 'café' <<<"$out" \
    && ok "$count_locale Unicode clear counts characters without printing the draft" || bad "$count_locale Unicode clear: exit $rc: $out"
  rs screen unicode
  ! grep -qF 'café' <<<"$out" && ok "$count_locale Unicode draft is cleared" || bad "$count_locale Unicode draft remains"
  rs stop unicode >/dev/null
done

echo "== idle notes a draft's first sight, and an empty box forgets it"
rs stop drafted
[ "$rc" = 0 ] && [ "$out" = "stopped drafted (claude exited)" ] && ok "stop: the fake claude quits on /exit, so stop does not sit out its wait" || bad "stop: exit $rc: $out"
rs start drafted drafted --mode default --no-remote-control
rs idle drafted
[ "$rc" = 6 ] && [ "$out" = typed ] && [ -f "$st/drafted.draft" ] && ok "idle says typed and records the first sight" || bad "idle: exit $rc: $out"
rs stop drafted >/dev/null

echo "== a busy session is left alone, with idle's word and code"
rm -f "$t/cleared.drafted"   # the Ctrl-C log of the earlier cases
rs start drafted drafted --mode default --no-remote-control
busy drafted
rs clear drafted --older-than 0
[ "$rc" = 1 ] && [ "$out" = busy ] && [ ! -e "$t/cleared.drafted" ] && ok "busy: exit 1, no key sent" || bad "busy: exit $rc: $out"
rs stop drafted >/dev/null
rs clear gone --older-than 5
[ "$rc" = 4 ] && [ "$out" = missing ] && ok "a session that is not there: missing, exit 4" || bad "missing: exit $rc: $out"

echo "== a session that is at a permission prompt, in a dialog, at a usage limit or exited is left alone"
for kind in dialog:dialog:9 limit:limit:7; do
  IFS=: read -r dir word code <<<"$kind"
  rs start "$dir" "$dir" --mode default --no-remote-control
  rs clear "$dir" --older-than 0
  [ "$rc" = "$code" ] && [ "$out" = "$word" ] && [ ! -e "$t/cleared.$dir" ] && ok "$word: exit $code, no key sent" || bad "$word: exit $rc: $out"
  rs stop "$dir" >/dev/null
done
rs start permission permission --mode default --no-remote-control
touch "$t/perm.permission"
for i in $(seq 1 40); do rs idle permission; [ "$rc" = 2 ] && break; sleep 0.25; done   # poll: the fake draws its prompt
rs clear permission --older-than 0
[ "$rc" = 2 ] && [ "$out" = permission ] && [ ! -e "$t/cleared.permission" ] && ok "permission: exit 2, no key sent" || bad "permission: exit $rc: $out"
rs stop permission >/dev/null
rs start dead dead --mode default --no-remote-control
pp=$(tmux display-message -p -t "=rs-dead:" '#{pane_pid}')
kill -9 $(pgrep -P "$pp" 2>/dev/null) 2>/dev/null; kill -9 "$pp" 2>/dev/null
for i in $(seq 1 40); do rs idle dead; [ "$rc" != 0 ] && [ "$rc" != 6 ] && break; sleep 0.25; done   # poll: claude gone
rs clear dead --older-than 0
{ [ "$rc" = 3 ] && [ "$out" = exited ] || [ "$rc" = 4 ] && [ "$out" = missing ]; } && [ ! -e "$t/cleared.dead" ] && ok "claude gone: '$out', exit $rc, no key sent" || bad "exited: exit $rc: $out"
rs stop dead >/dev/null 2>&1

echo "== a first-seen record does not outlive the draft it was made for"
rm -f "$t/cleared.drafted"
rs start drafted drafted --mode default --no-remote-control
rs idle drafted
[ "$rc" = 6 ] && [ -f "$st/drafted.draft" ] && ok "a draft seen: the record is made" || bad "record: exit $rc: $out"
age drafted 100
busy drafted
rs idle drafted
[ "$rc" = 1 ] && [ "$out" = busy ] && [ ! -e "$st/drafted.draft" ] && ok "idle says busy (the draft was submitted): the record is deleted" || bad "busy idle: exit $rc: $out; record: $(cat "$st/drafted.draft" 2>/dev/null)"
echo "$(date +%s) Stop" >> "$st/drafted.events"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && [ ! -e "$t/cleared.drafted" ] && ok "the same words typed again are a new draft: too new, nothing cleared" || bad "retyped: exit $rc: $out"
rs stop drafted >/dev/null
echo "== a submit with nobody watching ends the draft's age"
rs start drafted drafted --mode default --no-remote-control
rs idle drafted
age drafted 100
{ echo "$(date +%s) UserPromptSubmit"; echo "$(date +%s) Stop"; } >> "$st/drafted.events"   # the draft was submitted, and the same words typed again, with no idle between
rm -f "$t/cleared.drafted"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && [ ! -e "$t/cleared.drafted" ] && ok "a submit was journaled after the note, with no idle in between: the same words are a new draft, too new" || bad "submit: exit $rc: $out"
age drafted 100
rs clear drafted --older-than 5
[ "$rc" = 0 ] && grep -q '^cleared ' <<<"$out" && ok "and once that note is old it clears, the submit count now steady" || bad "later: exit $rc: $out"
rs stop drafted >/dev/null
[ ! -e "$st/drafted.draft" ] && ok "stop removes the first-seen record" || bad "stop left: $(cat "$st/drafted.draft")"
rs start drafted drafted --mode default --no-remote-control
rs idle drafted
printf '%s %s\n' "$(read -r h _ < "$st/drafted.draft"; echo "$h")" "$(( $(date +%s) - 100 ))" > "$st/drafted.draft"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && ok "a record with no submit count is not trusted: too new" || bad "no witness: exit $rc: $out"
rs stop drafted >/dev/null
echo "== a session that ended without stop leaves no first-seen record for its successor"
rs start drafted drafted --mode default --no-remote-control
{ echo "$(date +%s) UserPromptSubmit"; echo "$(date +%s) Stop"; } >> "$st/drafted.events"   # one submit, so the record holds a count of 1
rs idle drafted
age drafted 100
tmux kill-session -t "=rs-drafted"   # ended without stop: the events file and the record stay behind
[ -e "$st/drafted.draft" ] && ok "the record is left behind by a session that did not stop" || bad "no record left to test with"
rs start drafted drafted --mode default --no-remote-control
[ "$rc" = 0 ] && ok "restarted under the same name" || bad "restart: exit $rc: $out"
[ ! -e "$st/drafted.draft" ] && ok "start removes the old first-seen record" || bad "start left: $(cat "$st/drafted.draft")"
{ echo "$(date +%s) UserPromptSubmit"; echo "$(date +%s) Stop"; } >> "$st/drafted.events"   # the new session reaches the same count, nobody watching
rm -f "$t/cleared.drafted"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && grep -q 'draft too new' <<<"$out" && [ ! -e "$t/cleared.drafted" ] && ok "the same words in the new session are a new draft: too new, nothing cleared" || bad "restart, same count: exit $rc: $out"
rs stop drafted >/dev/null
echo "== no events file: never cleared"
rs start drafted drafted --mode default --no-remote-control
rs idle drafted
age drafted 100
mv "$st/drafted.events" "$st/drafted.events.away"
rm -f "$t/cleared.drafted"
rs clear drafted --older-than 5
[ "$rc" = 6 ] && [ "$out" = "no submit record; left" ] && [ ! -e "$t/cleared.drafted" ] && ok "a session with no events file is left, however old the draft looks" || bad "no events: exit $rc: $out"
mv "$st/drafted.events.away" "$st/drafted.events"
rs stop drafted >/dev/null

rs start clean clean --mode default --no-remote-control
printf '%s %s\n' "0000000000000000000000000000000000000000000000000000000000000000" "$(( $(date +%s) - 100 ))" > "$st/clean.draft"
busy clean
rs send clean "Reply with the word YES."
[ "$rc" = 0 ] && [ ! -e "$st/clean.draft" ] && ok "a send into an empty box deletes the record" || bad "send: exit $rc: $out; record left"
rs stop clean >/dev/null

echo "== text an earlier send left behind is not a draft"
rm -f "$t/cleared.drafted"
rs start drafted drafted --mode default --no-remote-control
printf %s "half typed words" > "$st/drafted.pending"
rs clear drafted --older-than 0
[ "$rc" = 0 ] && [ "$out" = "nothing to clear" ] && [ ! -e "$t/cleared.drafted" ] && ok "the pending record names the box text: nothing to clear, no key sent" || bad "pending: exit $rc: $out"
rs stop drafted >/dev/null

echo "== a draft that Ctrl-C cannot empty fails and says so"
rs start sticky sticky --mode default --no-remote-control
rs clear sticky --older-than 0
[ "$rc" = 5 ] && grep -q 'still in the prompt box' <<<"$out" && ! grep -q 'cleared' <<<"$out" && ! grep -q 'half typed' <<<"$out" && ok "exit 5, no 'cleared', the draft not printed" || bad "sticky: exit $rc: $out"
rs stop sticky >/dev/null

echo "== --save: capabilities and usage"
rs capabilities
grep -qx clear-save <<<"$out" && ok "capabilities lists clear-save" || bad "capabilities: $out"
for args in "--older-than 5 --save" "--older-than 5 --save a --save b" "--save f" "--older-than 5 --save f extra"; do
  rs clear nosuch $args
  [ "$rc" = 64 ] && grep -q 'remote-session clear <name>' <<<"$out" && ok "'$args' is a usage error (64)" || bad "$args: exit $rc: $out"
done
rs clear nosuch --older-than 5 --save ""
[ "$rc" = 64 ] && grep -q 'remote-session clear <name>' <<<"$out" && ok "an empty file name is a usage error (64)" || bad "empty --save: exit $rc: $out"
mkdir -p "$t/nopy"
# a PATH holding only what the script runs before it looks for python3, as small wrappers
for c in bash cat dirname readlink sed head tr; do printf '#!%s\nexec %q "$@"\n' "$(command -v bash)" "$(command -v "$c")" > "$t/nopy/$c"; chmod +x "$t/nopy/$c"; done
out=$(PATH=$t/nopy "$(command -v bash)" "$here/remote-session" clear nosuch --older-than 5 --save "$t/nopy.out" 2>&1); rc=$?
[ "$rc" = 64 ] && grep -q 'clear: --save needs python3' <<<"$out" && ok "no python3 on the caller: 64" || bad "no python3: exit $rc: $out"

mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
# old <name> <dir>: a session in <dir> whose draft, if it has one, was first seen 100 s ago
old() { rs start "$1" "$2" --mode default --no-remote-control; rs idle "$1"; [ ! -f "$st/$1.draft" ] || age "$1" 100; rm -f "$t/cleared.$2"; }
# end <name>: ends a test session without remote-session's stop
end() { tmux kill-session -t "=rs-$1" 2>/dev/null; rm -f "$st/$1.pending"; }
# unprinted: nothing in the last output (stdout and stderr) carries the draft or its marked line
unprinted() { ! grep -qE 'half typed|other words|first line|second line|rs-draft' <<<"$out"; }

echo "== --save: an existing file or a missing folder is refused before any ssh"
mkdir -p "$t/sshlog"
printf '%s\n' '#!/usr/bin/env bash' 'echo called >> "$SSH_CALLS"' > "$t/sshlog/ssh"; chmod +x "$t/sshlog/ssh"
echo keep > "$t/there.out"
ln -s "$t/nowhere" "$t/dangling.out"
for case in "$t/there.out|won't overwrite" "$t/dangling.out|won't overwrite" "$t/nofolder/f|no folder for"; do
  f=${case%%|*} say=${case#*|}
  rm -f "$t/ssh.calls"
  out=$(PATH=$t/sshlog:$PATH SSH_CALLS=$t/ssh.calls REMOTE_SESSION_HOST=fake-host "$here/remote-session" clear drafted --older-than 0 --save "$f" 2>&1); rc=$?
  [ "$rc" = 64 ] && grep -qF "clear: $say $f" <<<"$out" && [ ! -e "$t/ssh.calls" ] && ok "$say: 64, no ssh" || bad "$say: exit $rc: $out"
done
old drafted drafted
rs clear drafted --older-than 5 --save "$t/there.out"
[ "$rc" = 64 ] && [ ! -e "$t/cleared.drafted" ] && [ "$(cat "$t/there.out")" = keep ] && ok "an existing file: no Ctrl-C, the file unchanged" || bad "existing: exit $rc: $out"

echo "== --save: an old draft is saved, then cleared (local; a relative path is the caller's)"
mkdir -p "$t/cwd"
cd "$t/cwd"; rs clear drafted --save saved.out --older-than 5; cd "$t"
[ "$rc" = 0 ] && [ "$out" = "cleared 16 characters" ] && unprinted && ok "cleared 16 characters, exit 0, no draft or rs-draft line" || bad "save: exit $rc: $out"
printf %s "half typed words" | cmp -s - "$t/cwd/saved.out" && ok "the file holds exactly the draft" || bad "file: $(cat "$t/cwd/saved.out" 2>&1)"
[ "$(mode "$t/cwd/saved.out" 2>/dev/null)" = 600 ] && ok "mode 600" || bad "mode: $(mode "$t/cwd/saved.out" 2>&1)"
rs screen drafted
! grep -q 'half typed words' <<<"$out" && ok "the box is empty" || bad "screen: $out"
rs clear drafted --older-than 5 --save "$t/empty.out"
[ "$rc" = 0 ] && [ "$out" = "nothing to clear" ] && [ ! -e "$t/empty.out" ] && ok "an empty box: nothing to clear, no file" || bad "empty: exit $rc: $out"
rs stop drafted >/dev/null

echo "== --save: the same over ssh (the shared fake ssh), and a two-line draft"
rs_fake_ssh
for c in "drafted|16|half typed words" "twoline|22|first line"$'\n'"second line"; do
  IFS='|' read -r -d '' dir n text < <(printf '%s' "$c")
  old "$dir" "$dir"
  out=$(REMOTE_SESSION_HOST=fake-host "$here/remote-session" clear "$dir" --older-than 5 --save "$t/ssh-$dir.out" 2>&1); rc=$?
  [ "$rc" = 0 ] && [ "$out" = "cleared $n characters" ] && printf %s "$text" | cmp -s - "$t/ssh-$dir.out" && [ "$(mode "$t/ssh-$dir.out")" = 600 ] \
    && ok "$dir over ssh: the file holds exactly the draft, mode 600" || bad "$dir over ssh: exit $rc: $out; file: $(cat "$t/ssh-$dir.out" 2>&1)"
  rs screen "$dir"
  ! grep -qE 'half typed|first line|second line' <<<"$out" && ok "$dir over ssh: the box is empty" || bad "$dir screen: $out"
  rs stop "$dir" >/dev/null
done
rm -f "$t/bin/ssh"

echo "== --save writes no file when nothing is cleared"
# nofile <label> <exit> <output> <name>: the last clear ended that way, saved nothing and printed no draft. These sessions are
# stuck on purpose, so each is ended by its tmux session: a stop would sit out its wait on every one
nofile() { [ "$rc" = "$2" ] && grep -qE -e "$3" <<<"$out" && [ ! -e "$t/none.out" ] && unprinted && ok "$1: exit $2, no file, no draft printed" || bad "$1: exit $rc: $out"; rm -f "$t/none.out"; end "$4"; }
save=(--save "$t/none.out")
rs start drafted drafted --mode default --no-remote-control
rs clear drafted --older-than 50 "${save[@]}"; nofile "too new" 6 '^draft too new' drafted
old drafted drafted; printf %s "half typed words" > "$st/drafted.pending"
rs clear drafted --older-than 0 "${save[@]}"; nofile "a pending send's text" 0 '^nothing to clear$' drafted
old drafted drafted; busy drafted
rs clear drafted --older-than 0 "${save[@]}"; nofile "busy" 1 '^busy$' drafted
old dialog dialog
rs clear dialog --older-than 0 "${save[@]}"; nofile "dialog" 9 '^dialog$' dialog
old drafted drafted; mv "$st/drafted.events" "$st/drafted.events.away"
rs clear drafted --older-than 0 "${save[@]}"
mv "$st/drafted.events.away" "$st/drafted.events"; nofile "no submit record" 6 '^no submit record; left$' drafted
old limit limit
rs clear limit --older-than 0 "${save[@]}"; nofile "usage limit" 7 '^limit$' limit
rm -f "$t/perm.permission"
rs start permission permission --mode default --no-remote-control
touch "$t/perm.permission"
for i in $(seq 1 40); do rs idle permission; [ "$rc" = 2 ] && break; sleep 0.25; done   # poll: the fake draws its prompt
rs clear permission --older-than 0 "${save[@]}"; nofile "permission" 2 '^permission$' permission
rs clear gone --older-than 0 "${save[@]}"; nofile "missing" 4 '^missing$' gone
echo "== --save: once the host has sent the draft, the copy is kept on every end"
# kept <label> <exit> <output> <name>: the last clear ended that way, and the file holds the first draft
kept() { [ "$rc" = "$2" ] && grep -qE -e "$3" <<<"$out" && printf %s "half typed words" | cmp -s - "$t/kept.out" && [ "$(mode "$t/kept.out")" = 600 ] && unprinted && ok "$1: exit $2, the draft saved, not printed" || bad "$1: exit $rc: $out; file: $(cat "$t/kept.out" 2>&1)"; rm -f "$t/kept.out"; end "$4"; }
save=(--save "$t/kept.out")
old changing changing
rs clear changing --older-than 5 "${save[@]}"; kept "the draft changed under clear" 6 '^draft too new' changing
old popsdialog popsdialog
rs clear popsdialog --older-than 5 "${save[@]}"; kept "a dialog opened under clear" 9 '^dialog$' popsdialog
old sticky sticky
rs clear sticky --older-than 5 "${save[@]}"; kept "Ctrl-C could not empty it" 5 'still in the prompt box' sticky
mkdir -p "$t/gone2"
old changing changing
rs clear changing --older-than 5 --save "$t/gone2/f"
[ "$rc" = 6 ] && grep -qF "could not save $t/gone2/f" <<<"$out" && grep -q '^draft too new' <<<"$out" && unprinted && ok "a write that fails when nothing was cleared: the host's exit code, could not save" || bad "no write: exit $rc: $out"
end changing

echo "== --save: a box the copy can't hold is left alone; without --save it clears as before"
for d in pasted midpaste tall toponly; do
  case $d in pasted|midpaste) why='^left: the draft holds a pasted block' ;; *) why='^left: the draft runs above the top of the screen' ;; esac
  old "$d" "$d"
  rs clear "$d" --older-than 0 --save "$t/left-$d.out"
  [ "$rc" = 5 ] && grep -qE "$why" <<<"$out" && [ ! -e "$t/cleared.$d" ] && [ ! -e "$t/left-$d.out" ] && ok "$d with --save: exit 5, left:, no Ctrl-C, no file" || bad "$d: exit $rc: $out"
  rs clear "$d" --older-than 0
  case $d in
    toponly) [ "$rc" = 0 ] && [ "$out" = "nothing to clear" ] && ok "$d without --save: as before" || bad "$d plain: exit $rc: $out" ;;
    *) [ "$rc" = 0 ] && grep -q '^cleared ' <<<"$out" && [ -e "$t/cleared.$d" ] && ok "$d without --save: cleared as before" || bad "$d plain: exit $rc: $out" ;;
  esac
  end "$d"
done
old pasted pasted; printf %s "an earlier send" > "$st/pasted.pending"
rs clear pasted --older-than 0 --save "$t/pend.out"
[ "$rc" = 0 ] && [ "$out" = "nothing to clear" ] && [ ! -e "$t/pend.out" ] && ok "a pending send's placeholder is not a draft: nothing to clear" || bad "pending paste: exit $rc: $out"
end pasted

echo "== --save: a write that fails after the box was cleared says so, and prints no draft"
mkdir -p "$t/gone"
old vanishes vanishes
rs clear vanishes --older-than 5 --save "$t/gone/f"
[ "$rc" = 5 ] && [ "$out" = "remote-session: clear: cleared 16 characters but could not save $t/gone/f" ] && ok "the folder went away: exit 5" || bad "vanished: exit $rc: $out"
rs stop vanishes >/dev/null
old raced raced
rs clear raced --older-than 5 --save "$t/raced.out"
[ "$rc" = 5 ] && [ "$out" = "remote-session: clear: won't overwrite $t/raced.out" ] && [ "$(cat "$t/raced.out")" = someone-else ] && ok "the file appeared meanwhile: exit 5, left as it was" || bad "raced: exit $rc: $out"
rs stop raced >/dev/null

echo "== stop kills a deaf claude, one that ignores /exit"
rs start deaf deaf --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
# the cap: an idle stop waits 120 polls of 0.25 s plus each poll's own screen reads, about 40 s, and up to 50 s on a loaded
# host; a Mac without coreutils has no timeout, so the elapsed time is checked too
cut=$(command -v timeout || command -v gtimeout || true) began=$SECONDS
out=$(${cut:+"$cut" 90} "$here/remote-session" stop deaf 2>&1); rc=$?
took=$((SECONDS - began))
[ "$rc" = 0 ] && [ "$took" -le 90 ] && [ "$out" = "stopped deaf (claude didn't exit; killed)" ] && ! tmux has-session -t "=rs-deaf" 2>/dev/null && ok "stop ends it by killing the session, within 90s" || bad "deaf stop: exit $rc after ${took}s: $out"

rs_summary
