#!/usr/bin/env bash
# unit-tm-guard.sh: remote-session never ends a tmux server or a session it doesn't name. tm(), the one door to tmux,
# lifted out of the host-side script, refuses kill-server and a kill-session without an exact -t =<name> (or with -a),
# with tmux a shell function that logs; no other tmux call in that script can end anything; and stop refuses a name
# that isn't a slug before it builds its marker path from it. No tmux runs. Usage: tests/unit-tm-guard.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RS=$ROOT/bin/remote-session
. "$ROOT/tests/lib/host-body.sh"
rs_tmpdir
unset TMUX REMOTE_SESSION_TMUX_SOCKET XDG_CONFIG_HOME
export HOME=$t/home REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS=$t/work
mkdir -p "$HOME/.local/state/remote-session" "$t/work"
remote=$(rs_host_text "$ROOT")
tmfn=$(awk '/^tm\(\) \{/ { on = 1 } on { print } on && /; \}$/ { exit }' <<<"$remote")
grep -q '^tm() {' <<<"$tmfn" || { echo "couldn't read tm() from $ROOT/lib"; exit 2; }

# tmguard <tm arguments>: tm with a tmux that logs instead; prints rc and what reached tmux
tmguard() {
  bash -c 'SOCK=$1; shift
tmux() { echo "tmux $*" >> "$LOG"; }
fail() { echo "fail: $*"; exit 5; }
eval "$TMFN"; tm "$@"' tmguard "" "$@" 2>&1; echo "rc $?"
}
export TMFN=$tmfn LOG=$t/log

echo "== tm refuses what would end more than one named session"
for args in "kill-server" "kill-session" "kill-session -a" "kill-session -a -t =rs-x" "kill-session -t rs-x"; do
  rm -f "$LOG"; out=$(tmguard $args)
  grep -q 'rc 5' <<<"$out" && [ ! -f "$LOG" ] && ok "tm $args: refused (5), nothing reaches tmux" || bad "tm $args: $out; tmux got $(cat "$LOG" 2>/dev/null)"
done
rm -f "$LOG"; out=$(tmguard kill-session -t =rs-x)
grep -q 'rc 0' <<<"$out" && grep -qx 'tmux -u kill-session -t =rs-x' "$LOG" && ok "tm kill-session -t =rs-x reaches tmux" || bad "named kill-session: $out"
rm -f "$LOG"; out=$(tmguard kill-session -t '$3')
grep -q 'rc 5' <<<"$out" && [ ! -e "$LOG" ] && ok 'a bare numeric id cannot bypass the saved identity check' || bad "unguarded id: $out"
expr='#{==:#{pid}/#{session_id}/#{session_created},700/$3/1700}'
rm -f "$LOG"; out=$(tmguard if-shell -F -t '$3' "$expr" 'kill-session -t $3' '')
grep -q 'rc 0' <<<"$out" && [ -s "$LOG" ] && ok 'the exact server/id/creation conditional kill reaches tmux' || bad "conditional kill: $out"
marked='#{==:#{@rs_cli}/#{pid}/#{session_id}/#{session_created},codex/700/$3/1700}'
rm -f "$LOG"; out=$(tmguard if-shell -F -t '$3' "$marked" 'kill-session -t $3' '')
grep -q 'rc 0' <<<"$out" && [ -s "$LOG" ] && ok 'the exact marked identity condition reaches tmux' || bad "marked kill: $out"
for mixed in '#{==:#{@rs_cli}/#{pid}/#{session_id}/#{session_created},700/$3/1700}' '#{==:#{pid}/#{session_id}/#{session_created},codex/700/$3/1700}'; do
  rm -f "$LOG"; out=$(tmguard if-shell -F -t '$3' "$mixed" 'kill-session -t $3' '')
  grep -q 'rc 5' <<<"$out" && [ ! -e "$LOG" ] && ok 'mismatched mark forms are refused' || bad "mixed mark condition: $out"
done
for kind in target command false-arm extra condition; do
  rm -f "$LOG"
  case $kind in
    target) out=$(tmguard if-shell -F -t '$4' "$expr" 'kill-session -t $3' '') ;;
    command) out=$(tmguard if-shell -F -t '$3' "$expr" 'kill-session -a' '') ;;
    false-arm) out=$(tmguard if-shell -F -t '$3' "$expr" 'kill-session -t $3' 'kill-session -t $4') ;;
    extra) out=$(tmguard if-shell -F -t '$3' "$expr" 'kill-session -t $3' '' extra) ;;
    condition) out=$(tmguard if-shell -F -t '$3' '1' 'kill-session -t $3' '') ;;
  esac
  grep -q 'rc 5' <<<"$out" && [ ! -e "$LOG" ] && ok "conditional $kind mismatch stays refused" || bad "unsafe conditional $kind: $out"
done
for id in '$x' '$3suffix' 'rs-x'; do
  rm -f "$LOG"; out=$(tmguard kill-session -t "$id")
  grep -q 'rc 5' <<<"$out" && [ ! -e "$LOG" ] && ok 'a non-id bare target stays refused' || bad "unsafe session id: $out"
done
# tmux takes a bare -t rs-x as any session whose name starts with rs-x when no rs-x runs, so every target is exact
bare=$(grep -nE -- '-t "?\$S"?( |:|;|$)' <<<"$remote" || true)
[ -z "$bare" ] && ok "every tmux target names its session exactly (=\$S, or =\$S: for a pane)" || bad "bare targets: $bare"

echo "== no other way to end anything"
# a direct call: tmux at the start of a command (not in a comment or a message), other than tm's own
raw=$(grep -nE '(^|[;&|({]|\$\(|then|do) *tmux ' <<<"$remote" | grep -v '^[0-9]*: *#' | grep -vE 'tmux (-u |-V |has-session |list-panes |ls )' || true)
[ -z "$raw" ] && ok "every other direct tmux call only reads (-V, has-session, list-panes, ls)" || bad "direct tmux calls: $raw"
# the calls that reach the default server whatever $TMUX says: tm's own, and reads only
envc=$(grep -n 'env -u TMUX tmux' <<<"$remote" | grep -v '^[0-9]*: *#' | grep -vE 'env -u TMUX tmux -u (list-panes|ls|has-session) ' | grep -vF 'tmux -u "$@"' || true)
[ -z "$envc" ] && ok "every env -u TMUX tmux call is tm's own or only reads (list-panes, ls, has-session)" || bad "env -u TMUX calls: $envc"
[ "$(grep -c 'kill-server' <<<"$remote")" = "$(grep -c 'kill-server' <<<"$tmfn")" ] && ok "kill-server appears only in the guard" || bad "kill-server outside tm: $(grep -n kill-server <<<"$remote")"

echo "== nothing types text into a pane outside the typing lock"
# two typers at once leave a command twice in the box, so the one door for text is put(), which refuses without the lock
# typers <text>: the host functions that call put, one name a line (a call outside any function shows as -)
typers() { awk '/^[a-z_]+\(\) *\{/ { f = $0; sub(/\(.*/, "", f) } /^\}/ { f = "" } !/^[[:space:]]*#/ && /(^|[;&|{]|then|do)[[:space:]]*put([[:space:]]|$)/ { print (f == "" ? "-" : f) }' <<<"$1" | sort -u | tr '\n' ' '; }
[ "$(typers "$remote")" = "codex_type exit_claude paste_prompt reload_typing rs_login_cmd " ] && ok "put is called only by codex_type, exit_claude, paste_prompt, reload_typing and rs_login_cmd" || bad "put callers: $(typers "$remote")"
[ "$(typers "$remote"$'\n''  put /exit')" != "$(typers "$remote")" ] && ok "a put added outside them is seen" || bad "a planted put was not seen"
[ "$(grep -v '^[[:space:]]*#' <<<"$remote" | grep -cE '(load|paste|set)-buffer')" = 2 ] && ok "only put loads and pastes a buffer" || bad "buffer calls: $(grep -nE '(load|paste|set)-buffer' <<<"$remote")"
putfn=$(awk '/^put\(\) \{/ { on = 1 } on { print } on && /^\}$/ { exit }' <<<"$remote")
out=$(bash -c 'TLOCK="" S=rs-x; tm() { echo "tmux $*"; }; fail() { echo "fail: $*"; exit 5; }; eval "$1"; put hello' put "$putfn" 2>&1); rc=$?
[ "$rc" = 5 ] && [ "$out" = "fail: put without the typing lock" ] && ok "put without the lock is refused, nothing reaches tmux" || bad "put without the lock: $rc: $out"

echo "== every tmux call asks for UTF-8 output"
# Without a UTF-8 locale tmux writes a tab in its format output as an underscore, which the script's tab splitting misreads, so
# every tmux call runs with -u, in tm() and in the raw calls beside it. Only tmux -V (the version) may go without it.
# The flag is tmux's first argument, straight after the word (`tmux -u -L x ...`, never `tmux -L x -u`).
# untagged <file>: the numbered lines with a tmux call (after ; & | ( { ! $( then do if else command exec xargs, or at the line's start) that has
# neither -u nor -V right after the word, every call on a line checked; comment lines are skipped
untagged() {
  awk '/^[[:space:]]*#/ { next }
       { l = $0
         while (match(l, /(^|[;&|({!]|\$\(|then|do|if|else|command|exec|xargs) *tmux( |$)/)) {
           l = substr(l, RSTART + RLENGTH)
           if (l !~ /^(-u|-V)( |$)/) { print NR ":" $0; break }
         } }' "$1"
}
rs_all_text "$ROOT" > "$t/all"   # the entry and every host file, one line after another
missing=$(untagged "$t/all")
[ -z "$missing" ] && ok "every tmux call in the script has -u (or is tmux -V)" || bad "tmux without -u: $(tr '\n' ' ' <<<"$missing")"
# the check itself: a copy with raw calls without -u (alone, after if, second on a line, after command, and with -u after -L) must fail it, naming each line
cp "$t/all" "$t/copy"; printf '%s\n' 'probe=$(tmux list-panes -a -F "#{session_name}")' 'if tmux has-session -t x; then :; fi' 'tmux -u ls; tmux ls' 'command tmux ls' 'tmux -L x -u ls' >> "$t/copy"
last=$(wc -l < "$t/copy" | tr -d ' ')
caught=$(untagged "$t/copy" | grep -cE "^($((last - 4))|$((last - 3))|$((last - 2))|$((last - 1))|$last):" || true)
[ "$caught" = 5 ] && ok "raw tmux calls without -u added to the script text are caught, with their line numbers ($((last - 4)) to $last)" || bad "the check caught $caught of 5 added raw tmux calls at lines $((last - 4)) to $last"

echo "== stop refuses a name that is not a slug"
# a name that isn't a slug is refused before stop builds a marker path from it: ../x.plain sits outside the state folder
: > "$HOME/.local/state/x.plain"
out=$("$RS" stop ../x 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q 'name is a lowercase slug' <<<"$out" && [ -f "$HOME/.local/state/x.plain" ] \
  && ok "stop ../x is refused (5) and leaves ../x.plain, outside the state folder, alone" || bad "stop ../x: exit $rc: $out; marker $([ -f "$HOME/.local/state/x.plain" ] && echo kept || echo removed)"

echo "== a host:name value is refused with the fix, and the help says what <name> is"
# A caller's host:name label is not a session name; <name> is the session name alone. Every command that takes a name refuses
# host:name with exit 5 and says which name to give. No tmux runs: the refusal comes before any tmux call.
for cmd in "send box:session-a hi:session-a" "workspace box:x /tmp:x" "start box:x x --mode default --tmux-name ok:x"; do
  args=${cmd%:*}; want=${cmd##*:}
  out=$("$RS" $args 2>&1); rc=$?
  [ "$rc" = 5 ] && grep -q "give '$want'" <<<"$out" && ok "$args: refused (5), prints give '$want'" || bad "$args: exit $rc: $out"
done
out=$("$RS" start Bad_Name x --mode default 2>&1); rc=$?
[ "$rc" = 5 ] && grep -q 'lowercase slug' <<<"$out" && grep -q 'the session name start was given' <<<"$out" && ok "start Bad_Name: refused (5), still says lowercase slug, and what the name is" || bad "start Bad_Name: exit $rc: $out"
out=$("$RS" 2>&1); rc=$?
grep -qi 'never host:name' <<<"$out" && ok "the no-argument usage says <name> is never host:name" || bad "usage lacks 'never host:name': $out"
# convergence guard: one literal copy of the session-name pattern, so no check of a name can drift from the others
n=$(grep -cF '^[a-z0-9][a-z0-9-]{0,40}$' "$t/all")
[ "$n" = 1 ] && ok "the session-name pattern is written once in remote-session" || bad "the pattern appears $n times in remote-session (want 1)"

rs_summary
