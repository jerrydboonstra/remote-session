#!/usr/bin/env bash
# Unmarked Codex is refused before Claude dispatch; screen remains read-only.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup

notice='unmarked runs Codex but was not started by remote-session start --cli codex; restart it that way to use idle or send with it'
command="RS_EVENTS=$(printf %q "$state/unmarked.events") $(printf %q "$t/bin/codex"); sleep 600"
tmux -u new-session -d -s rs-unmarked -x 200 -y 50 "$command"
rs_wait_file "$t/log/unmarked/pid"
rs_wait_pane '=rs-unmarked:' 'Ask Codex to do anything'
pane_pid=$(tmux display-message -p -t '=rs-unmarked:' '#{pane_pid}')
[ "$pane_pid" != "$(cat "$t/log/unmarked/pid")" ] && ok 'Codex runs below the pane shell' || bad 'Codex fixture has no parent shell'
[ -z "$(tmux display-message -p -t '=rs-unmarked:' '#{@rs_cli}')" ] && ok 'fixture is unmarked' || bad 'fixture was marked'

before=$(tmux capture-pane -p -t '=rs-unmarked:')
rs idle unmarked --why
[ "$rc" = 5 ] && ok 'unmarked idle refuses with 5' || bad "unmarked idle: wanted 5, got $rc: $out"
[ "$out" = "remote-session: $notice" ] && ok 'unmarked idle names the cause and restart' || bad "unmarked idle diagnostic: $out"
rs send unmarked 'leave the input alone'
[ "$rc" = 5 ] && [ "$out" = "remote-session: $notice" ] && ok 'unmarked send refuses with the named line' || bad "unmarked send diagnostic: $rc: $out"
after=$(tmux capture-pane -p -t '=rs-unmarked:')
[ "$before" = "$after" ] && [ ! -e "$t/log/unmarked/keys" ] && ok 'refusals send no keys and preserve the pane' || bad 'refusals typed into the unmarked pane'
[ -z "$(tmux display-message -p -t '=rs-unmarked:' '#{@rs_cli}')" ] && ok 'refusal never adopts or marks the session' || bad 'refusal marked the session'
rs screen unmarked
[ "$rc" = 0 ] && grep -qF 'Ask Codex to do anything' <<<"$out" && ok 'screen still reads the unmarked session' || bad "unmarked screen: $rc: $out"
rs list
[ "$rc" = 0 ] && grep -qxF 'unmarked codex?' <<<"$out" && ok 'list names an unmarked Codex without exited' || bad "unmarked list: $rc: $out"

# A nonempty mark is outside the unmarked refusal.
tmux set-option -t '=rs-unmarked:' @rs_cli other
rs idle unmarked
[ "$rc" = 3 ] && [ "$out" = exited ] && ok 'other marks retain their existing path' || bad "other mark: $rc: $out"
tmux set-option -u -t '=rs-unmarked:' @rs_cli

# Neither provider alive still means exited.
tmux new-session -d -s rs-dead 'sleep 600'
rs idle dead
[ "$rc" = 3 ] && [ "$out" = exited ] && ok 'unmarked dead session still reads exited' || bad "dead: $rc: $out"
rs list
[ "$rc" = 0 ] && grep -qxF 'dead exited' <<<"$out" && ok 'list keeps exited for a dead session' || bad "dead list: $rc: $out"

# A Codex child does not turn a live Claude session into an unmarked-Codex refusal.
rs_claude_copy sleep "$t/runtime/claude"
command="$(printf %q "$t/runtime/claude") 600 & RS_EVENTS=$(printf %q "$state/mixed.events") $(printf %q "$t/bin/codex"); wait"
tmux new-session -d -s rs-mixed -x 200 -y 50 "$command"
rs_wait_file "$t/log/mixed/pid"
rs idle mixed
case "$rc:$out" in
  0:idle|1:busy|2:permission|6:typed|9:dialog) ok 'live Claude plus Codex retains Claude state handling' ;;
  *) bad "mixed providers: $rc: $out" ;;
esac

started marked
rs idle marked --why
[ "$rc" = 0 ] && [ "$out" = $'idle\nsource: screen, ready' ] && ok 'marked Codex retains its reader' || bad "marked: $rc: $out"
stopped marked
rs_summary
