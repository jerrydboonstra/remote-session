#!/usr/bin/env bash
# Mark-only dispatch, safe routing, error handling, respawn, all-pane list and pre-wait state cleanup.
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/codex.sh"
unset TMUX
codex_setup
trap 'touch "$t/release"; rs_tmux_end outer; rs_tmux_end; rm -rf "$t"' EXIT
real=$(command -v tmux)
cat > "$t/bin/tmux" <<EOS
#!/usr/bin/env bash
case " \$* " in
  *display-message*'@rs_cli'*) [ ! -e "$t/read-error" ] || { echo 'permission denied (synthetic)' >&2; exit 1; } ;;
  *' list-panes -s '*) [ ! -e "$t/snapshot-error" ] || { echo 'snapshot unavailable (synthetic)' >&2; exit 1; } ;;
  *' if-shell '*) if [ -e "$t/respawn" ]; then
    rm "$t/respawn"
    "$real" -u respawn-pane -k -t '=rs-respawn:' 'sleep 600' || exit 1
    printf 'conditional arguments: %s\\n' "\$*" >> "$t/respawn-details"
  fi ;;
esac
exec "$real" "\$@"
EOS
chmod +x "$t/bin/tmux"
started demo
mark=$(tmux show-option -v -t '=rs-demo:' @rs_cli 2>&1); mark_rc=$?
[ "$mark_rc" = 0 ] && [ "$mark" = codex ] && ok 'kind lives in the tmux session' || bad "mark missing: $mark_rc: $(printf %q "$mark")"
for cmd in clear rc approve deny reload; do
  args=(); case $cmd in clear) args=(--older-than 0) ;; rc) args=(on) ;; esac
  rs "$cmd" demo ${args[@]+"${args[@]}"}
  [ "$rc" = 5 ] && grep -qF "demo is a Codex session; $cmd doesn't support Codex yet" <<<"$out" && [ ! -e "$t/log/demo/keys" ] \
    && ok "$cmd refuses without typing" || bad "$cmd: $rc: $out"
done
before=$(ls -la "$state")
rs idle demo --why
[ "$rc" = 0 ] && [ "$out" = $'idle\nsource: screen, ready' ] && [ ! -e "$t/log/demo/keys" ] && [ "$(ls -la "$state")" = "$before" ] \
  && ok 'Codex idle reads the screen without typing or state writes' || bad "idle: $rc: $out"
rs screen demo
[ "$rc" = 0 ] && grep -q 'Ask Codex to do anything' <<<"$out" && ok 'screen works' || bad "screen: $rc: $out"
rs list
grep -qx 'demo codex' <<<"$out" && ok 'list says codex' || bad "list: $out"
# The original pane may change; a second pane still contains Codex and the session mark stays decisive.
tmux respawn-pane -k -t '=rs-demo:' 'sleep 600'
cmd="RS_EVENTS=$(printf %q "$state/other.events") $(printf %q "$t/bin/codex")"
tmux split-window -d -t '=rs-demo:' "$cmd"
rs_wait_file "$t/log/other/pid"
rs list
grep -qx 'demo codex' <<<"$out" && ok 'list finds Codex in any pane' || bad "split list: $out"
stopped demo
started idlequit
tmux respawn-pane -k -t '=rs-idlequit:' 'sleep 600'
rs idle idlequit --why
[ "$rc" = 3 ] && [ "$out" = $'exited\nsource: screen, exited' ] && ok 'quit Codex reads exited' || bad "idle exited: $rc: $out"
stopped idlequit
started respawn
touch "$t/respawn"
rs stop respawn
[ "$rc" = 0 ] && ! tmux has-session -t '=rs-respawn' 2>/dev/null && ok 'respawn between gate and kill still ends the same session' || bad "respawn: $rc: $out; $(cat "$t/respawn-details" 2>/dev/null)"
started snapshot
touch "$t/snapshot-error"
rs stop snapshot
[ "$rc" = 0 ] && grep -q "couldn't check for processes left by snapshot" <<<"$out" && ! tmux has-session -t '=rs-snapshot' 2>/dev/null \
  && ok 'failed snapshot is reported, never treated as an empty report' || bad "snapshot: $rc: $out"
rm "$t/snapshot-error"
for custom in no yes; do
  args=(); name=unreadable
  [ "$custom" != yes ] || { args=(--tmux-name custom); name=custom; }
  rs start unreadable demo --cli codex --mode auto ${args[@]+"${args[@]}"}
  [ "$rc" = 0 ] || bad "unreadable setup: $rc: $out"
  touch "$t/read-error"
  rs stop "$name"
  [ "$rc" = 5 ] && grep -q "kind couldn't be read" <<<"$out" && tmux has-session -t "=$([ "$custom" = yes ] && echo custom || echo rs-unreadable)" \
    && ok 'unreadable mark changes nothing' || bad "unreadable: $rc: $out"
  [ "$custom" != yes ] || { [ -s "$state/custom.plain" ] && ok 'unreadable custom mark keeps its plain file' || bad 'plain marker was removed'; }
  rs list
  [ "$rc" = 5 ] && grep -q "kind couldn't be read" <<<"$out" && ok 'list propagates a kind read error' || bad "list read error: $rc: $out"
  rm "$t/read-error"; stopped "$name"
done
# A marked session running a fake process named claude is still skipped by reload --all.
started reloadmark
rs_claude_copy sleep "$t/claude"
tmux respawn-pane -k -t '=rs-reloadmark:' "exec $(printf %q "$t/claude") 600"
before=$(tmux capture-pane -p -t '=rs-reloadmark:')
rs reload --all
after=$(tmux capture-pane -p -t '=rs-reloadmark:')
[ "$rc" = 0 ] && grep -q 'not Claude Code' <<<"$out" && [ "$before" = "$after" ] && ok 'reload all types nothing into marked fake Claude' || bad "reload all: $rc: $out"
stopped reloadmark
# During the survivor wait, a new session of the same name keeps every new state file.
echo hup-ready > "$t/how"
started reborn
echo old > "$state/reborn.codex-exit"
"$root/bin/remote-session" stop reborn > "$t/stop.out" 2>&1 & stop_pid=$!
for _ in $(seq 1 50); do [ -e "$state/reborn.codex-exit" ] || break; sleep 0.1; done # poll: state cleanup marks entry to the reporting wait.
tmux new-session -d -s rs-reborn 'sleep 600'
for suffix in status settings.json plain last-screen; do echo successor > "$state/reborn.$suffix"; done
stop_rc=0; wait "$stop_pid" || stop_rc=$?
[ "$stop_rc" = 0 ] && grep -q 'still running after reborn ended:' "$t/stop.out" && tmux has-session -t '=rs-reborn' \
  && [ "$(cat "$state/reborn.status")" = successor ] && [ "$(cat "$state/reborn.last-screen")" = successor ] \
  && ok 'successor state made during wait survives' || bad "successor: $stop_rc: $(cat "$t/stop.out")"
tmux kill-session -t '=rs-reborn'
echo ready > "$t/how"
# Both marked and unmarked default-server sessions, while the caller is inside a different server with a socket configured.
started keep
sock=$(tmux display-message -p -t '=rs-keep:' '#{socket_path}')
server=$(tmux display-message -p -t '=rs-keep:' '#{pid}')
id=$(tmux display-message -p -t '=rs-keep:' '#{session_id}')
rs stop missing
[ "$rc" = 0 ] && tmux has-session -t '=rs-keep' && ok 'missing stop does not adopt another marked session' || bad "missing: $rc: $out"
TMUX="$sock,$server,${id#\$}" rs stop missing
[ "$rc" = 0 ] && tmux has-session -t '=rs-keep' && ok 'missing name with an attached marked session is still missing' || bad "attached missing: $rc: $out"
tmux -u -L outer new-session -d -s caller 'sleep 600'
outer=$(tmux -u -L outer display-message -p -t '=caller:' '#{socket_path},#{pid},#{session_id}'); outer=${outer/\$/}
TMUX="$outer" REMOTE_SESSION_TMUX_SOCKET=absent rs stop keep
[ "$rc" = 0 ] && grep -q '(codex session ended)' <<<"$out" && tmux -u -L outer has-session -t '=caller' \
  && ok 'marked default-server stop preserves caller routing' || bad "marked default: $rc: $out"
command='unset $(env | awk '\''END {print "RS_SCRUB_NONE"}'\''); exec sleep 600'
tmux new-session -d -s rs-unmarked "$command"
touch "$state/unmarked.events"
TMUX="$outer" REMOTE_SESSION_TMUX_SOCKET=absent rs stop unmarked
[ "$rc" = 0 ] && ! grep -q 'codex session' <<<"$out" && ! tmux has-session -t '=rs-unmarked' 2>/dev/null && tmux -u -L outer has-session -t '=caller' \
  && ok 'unmarked default-server stop keeps original behavior and routing' || bad "unmarked default: $rc: $out"
rs_tmux_end outer; rs_tmux_end
rs idle absent
[ "$out" = missing ] && [ "$rc" = 4 ] && ok 'idle with no server keeps original missing behavior' || bad "idle missing: $rc: $out"
rs stop absent
[ "$rc" = 0 ] && grep -q 'was not running' <<<"$out" && ok 'second stop after last server ended works' || bad "no server: $rc: $out"
printf 'demo https://example.invalid/session demo\n' > "$state/cloud.cloud"
rs stop cloud
[ "$rc" = 0 ] && [ ! -e "$state/cloud.cloud" ] && ok 'cloud stop with no server keeps its behavior' || bad "cloud: $rc: $out"
# Every cycle ends the only session, exercising tmux 3.6's two shutdown replies without a timing workaround.
for iteration in $(seq 1 20); do
  started only
  rs stop only
  [ "$rc" = 0 ] && ! tmux has-session -t '=rs-only' 2>/dev/null &&
    ok "only session ended ($iteration/20)" || bad "only session stop ($iteration/20): $rc: $out"
done
rs_summary
