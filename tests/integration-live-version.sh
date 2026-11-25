#!/usr/bin/env bash
# integration-live-version.sh: `remote-session start` gives one warning, when the host's Claude Code is a version tests/live.sh has
# not passed on (live.sh records the version in <state>/live-passed-version on a pass), and still starts. A fake claude
# reports a version and a fake ssh runs the host-side script here, in a throwaway tmux server and HOME.
# Runs offline. Usage: tests/integration-live-version.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
rec=$HOME/.local/state/remote-session/live-passed-version
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
rs_fake_ssh
rs_fake_claude "$t/bin/claude" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in
  --version) [ -z "${FAKE_CLAUDE_SILENT:-}" ] || exit 0
     [ -z "${FAKE_CLAUDE_BANNER:-}" ] || echo "welcome back, profile banner"
     echo "${FAKE_CLAUDE_VERSION:-3.1.4} (Claude Code)" ;;
  *) echo "$(date +%s) SessionStart" >> "$RS_EVENTS"; printf '❯ \n\n  ⏸ manual mode on\n'; exec sleep 600 ;;
esac
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { "$here/bin/remote-session" "$@" 2>&1; }
start() { rs start "$1" run --mode default --no-remote-control; }

echo "== no record: one warning, naming the version, saying the start stands and giving the command for this host"
rm -f "$rec"; out=$(start norec); rc=$?
[ "$rc" = 0 ] && grep -q 'started norec' <<<"$out" && ok "it starts" || bad "start: exit $rc: $out"
[ "$(grep -c 'warning:' <<<"$out")" = 1 ] && grep -qF "warning: started anyway; tests/live.sh hasn't passed on this host's version, 3.1.4 (Claude Code)" <<<"$out" && ok "one warning, saying it started and naming the version" || bad "warning: $out"
grep -qF "from the remote-session plugin folder on the calling machine ($(cd -P "$here" && pwd)), run: REMOTE_SESSION_HOST=fake-host bash tests/live.sh" <<<"$out" && ok "the command names this host and where to run it" || bad "command: $out"
rs stop norec >/dev/null

echo "== a recorded version that matches: no warning"
echo "3.1.4 (Claude Code)" > "$rec"; out=$(start same); rc=$?
[ "$rc" = 0 ] && ! grep -q 'warning' <<<"$out" && ok "silent on the version live.sh passed on" || bad "exit $rc: $out"
rs stop same >/dev/null

echo "== a new version: a warning again, and the start stands"
out=$(FAKE_CLAUDE_VERSION=3.2.0 start newer); rc=$?
[ "$rc" = 0 ] && grep -q 'started newer' <<<"$out" && grep -q 'warning:.*3.2.0' <<<"$out" && ok "warns on a version it hasn't passed on" || bad "exit $rc: $out"
rs stop newer >/dev/null

echo "== a profile banner before the version: the version line is what is compared"
echo "3.1.4 (Claude Code)" > "$rec"; out=$(FAKE_CLAUDE_BANNER=1 start banner); rc=$?
[ "$rc" = 0 ] && ! grep -q 'warning' <<<"$out" && ok "silent: the banner is not taken for the version" || bad "exit $rc: $out"
rs stop banner >/dev/null

echo "== claude prints no version, with a version recorded: no warning, and the start stands"
echo "3.1.4 (Claude Code)" > "$rec"; out=$(FAKE_CLAUDE_SILENT=1 start silent); rc=$?
[ "$rc" = 0 ] && grep -q 'started silent' <<<"$out" && ! grep -q 'warning' <<<"$out" && ok "nothing to compare, nothing said" || bad "exit $rc: $out"
rs stop silent >/dev/null

rs_summary
