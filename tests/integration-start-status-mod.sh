#!/usr/bin/env bash
# integration-start-status-mod.sh: what `start` gives claude for the status mod. On Claude Code 2.1.287 or later the launch
# carries RS_STATUS and --plugin-dir <state>/mod, and the mod's files are written there; on an older one, or with
# REMOTE_SESSION_STATE_SOURCE=screen, neither. An old status file is gone before claude starts. A host whose managed settings
# refuse --plugin-dir (disableSideloadFlags) gets one restart without it, with one line naming the dropped path. A fake claude
# in a throwaway tmux server (TMUX_TMPDIR, its own HOME), its version set by RS_FAKE_CLAUDE_VERSION, and a fake ssh.
# Runs offline. Usage: tests/integration-start-status-mod.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL XDG_CONFIG_HOME; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_claude_copy sleep "$t/sleeper/claude"
S=$HOME/.local/state/remote-session
# a fake claude: --version prints $RS_FAKE_CLAUDE_VERSION (local mode: the host script inherits it);
# as a session it counts the launch, records its arguments, RS_STATUS and whether a status file was already there, logs
# SessionStart and draws a prompt. With $t/refuse it refuses --plugin-dir in Claude Code 2.1.332's own words and exits
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "\${RS_FAKE_CLAUDE_VERSION:-9.9.9} (fake)" ;;
  *) echo launch >> "$t/launches"
     if [ -e "$t/refuse" ]; then case " \$* " in *" --plugin-dir "*)
       echo "Error: --plugin-dir is disabled by your organization's managed settings (disableSideloadFlags). Plugins, custom agents, and MCP servers can only be loaded from sources your administrator has approved."; exit 1 ;; esac; fi
     printf '%s\n' "\$@" > "$t/args"; echo "\${RS_STATUS-unset}" > "$t/rsstatus"
     if [ -n "\${RS_STATUS:-}" ] && { [ -e "\$RS_STATUS" ] || [ -e "\$RS_STATUS.tmp" ]; }; then echo stale > "$t/stale"; fi
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     # with $t/quotes a running claude shows the refusal's words, as a resumed conversation that holds them would
     if [ -e "$t/quotes" ]; then echo "  earlier: the host refused it (disableSideloadFlags)"; printf '❯ \n\n  ⏸ manual mode on\n'; exec "$t/sleeper/claude" 600; fi
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
rs() { "$here/remote-session" "$@" 2>&1; }
after() { grep -A1 -x -- "$1" "$t/args" 2>/dev/null | tail -1; }
begin() { rm -f "$t/args" "$t/rsstatus" "$t/stale" "$t/launches"; export RS_FAKE_CLAUDE_VERSION=$1; echo "$1 (fake)" > "$S/live-passed-version"; }
carries() { [ "$(after --plugin-dir)" = "$S/mod" ] && [ "$(cat "$t/rsstatus" 2>/dev/null)" = "$S/$1.status" ]; }
neither() { [ -s "$t/args" ] && ! grep -qx -- --plugin-dir "$t/args" && [ "$(cat "$t/rsstatus" 2>/dev/null)" = unset ]; }
seen() { echo "args: $(tr '\n' ' ' 2>/dev/null < "$t/args"); RS_STATUS: $(cat "$t/rsstatus" 2>/dev/null)"; }

echo "== 2.1.287 and later: RS_STATUS and --plugin-dir"
for v in 2.1.287 2.1.332 2.2.0 3.0.0; do
  begin "$v"; : > "$S/new.status"; : > "$S/new.status.tmp"
  out=$(rs start new run --mode default); rc=$?
  [ "$rc" = 0 ] && carries new && ok "$v carries both" || bad "$v: exit $rc: $out; $(seen)"
  [ ! -e "$t/stale" ] && ok "$v: an old status file was removed before claude started" || bad "$v: claude saw an old status file"
  rs stop new >/dev/null
done
for f in .claude-plugin/plugin.json hooks/hooks.json hooks/register.js; do
  [ -s "$S/mod/$f" ] && ok "the mod's $f is written" || bad "no $S/mod/$f"
done

echo "== older Claude Code: neither"
for v in 2.1.286 2.0.999 1.9.999; do
  begin "$v"; out=$(rs start old run --mode default); rc=$?
  [ "$rc" = 0 ] && neither && ok "$v carries neither" || bad "$v: exit $rc: $out; $(seen)"
  rs stop old >/dev/null
done

echo "== REMOTE_SESSION_STATE_SOURCE=screen: neither"
begin 2.1.332; out=$(REMOTE_SESSION_STATE_SOURCE=screen rs start sw run --mode default); rc=$?
[ "$rc" = 0 ] && neither && ok "neither" || bad "exit $rc: $out; $(seen)"
rs stop sw >/dev/null

echo "== a host that refuses --plugin-dir: one restart without it, one line naming the path"
begin 2.1.332; touch "$t/refuse"
started=$(date +%s); out=$(rs start ref run --mode default); rc=$?; took=$(( $(date +%s) - started ))
[ "$rc" = 0 ] && neither && ok "the session is up, without the flag and without RS_STATUS" || bad "exit $rc: $out; $(seen)"
[ "$(grep -c . "$t/launches")" = 2 ] && ok "claude was launched twice" || bad "launches: $(grep -c . "$t/launches")"
[ "$(grep -c '^plugin-dir:' <<<"$out")" = 1 ] && grep -qF "plugin-dir: $S/mod dropped" <<<"$out" && ok "one line names the dropped path" || bad "lines: $out"
[ "$took" -lt 40 ] && ok "no timeout was waited out (${took}s)" || bad "took ${took}s"
rs stop ref >/dev/null; rm -f "$t/refuse"

echo "== the same words on the screen of a claude that is running: no restart"
begin 2.1.332; touch "$t/quotes"
out=$(rs start qt run --mode default); rc=$?
[ "$rc" = 0 ] && carries qt && [ "$(grep -c . "$t/launches")" = 1 ] && ! grep -q '^plugin-dir:' <<<"$out" \
  && ok "one launch, with the mod" || bad "exit $rc: $out; launches: $(grep -c . "$t/launches"); $(seen)"
rs stop qt >/dev/null; rm -f "$t/quotes"
rs_summary
