#!/usr/bin/env bash
# integration-local-trust.sh: with REMOTE_SESSION_HOST=local, start accepts trust only for a folder under the home folder
# or REMOTE_SESSION_RUNS (never the home folder itself, the state folder, or a link out of both), and preflight checks
# trust where starts run. Each check is one start or one preflight; functional-local-mode.sh drives a session's life.
# A fake claude runs in a throwaway tmux server (TMUX_TMPDIR, its own HOME); a fake ssh fails the test if anything
# calls it. Runs offline, on Linux or a Mac. Usage: tests/integration-local-trust.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
export REMOTE_SESSION_RUNS=$t/work
mkdir -p "$HOME/runs" "$t/work" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
cat > "$HOME/.claude.json" <<JSON
{"hasCompletedOnboarding": true, "projects": {"$t/work": {"hasTrustDialogAccepted": true}, "$t/work/sub": {"hasTrustDialogAccepted": false}}}
JSON

printf '#!/usr/bin/env bash\necho "ssh $*" >> %q\nexit 255\n' "$t/ssh-called" > "$t/bin/ssh"
# a fake claude: records its arguments and directory, logs the SessionStart event the hooks would, draws a prompt and
# waits in a copy of sleep named as claude's binary is ($FAKE_NAME), since tmux names the pane's command from the
# program running. macOS kills a copy of its own signed sleep, so there it takes Homebrew's gsleep; Ubuntu's uutils sleep runs only under its own
# name, so there it takes gnusleep
rs_claude_copy sleep "$t/sleeper/claude" "$t/sleeper/9.9.9"
rs_fake_claude "$t/bin/claude" <<EOS2
#!/usr/bin/env bash
# preflight's calls: --version, auth status, -p
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
{ pwd; printf '%s\n' "\$@"; } > "$t/args"
env > "$t/env"
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/sleeper/\${FAKE_NAME:-claude}" 600
EOS2
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }

echo "== the trust root"
# a caller that picks its own workspace below the home folder, as a handoff launcher does
# (~/proj/<repo>-worktrees/<name>): start runs there and accepts trust for that one folder
rs start wt "$HOME/proj/repo-worktrees/w1" --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args" 2>/dev/null)" = "$HOME/proj/repo-worktrees/w1" ] && ok "a dir below the home folder, outside \$REMOTE_SESSION_RUNS, starts" \
  || bad "below home: exit $rc: $out"
python3 -c 'import json, sys; p = json.load(open(sys.argv[1]))["projects"]; sys.exit(0 if p.get(sys.argv[2], {}).get("hasTrustDialogAccepted") and not p.get(sys.argv[3], {}).get("hasTrustDialogAccepted") else 1)' \
  "$HOME/.claude.json" "$HOME/proj/repo-worktrees/w1" "$HOME" && ok "trust is recorded for that folder only, not the home folder" || bad "below home: trust not as expected"
rs stop wt
rs start home "$HOME" --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q "is the home folder; trust there would cover every folder under it" <<<"$out" && ok "the home folder itself is refused (5)" \
  || { bad "home: exit $rc: $out"; rs stop home; }
mkdir -p "$t/outside"
rs start out "$t/outside/x" --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q "is outside $HOME and $t/work; start in a folder under one of them" <<<"$out" && ok "a dir outside both is refused (5), saying where a start can go" \
  || { bad "outside: exit $rc: $out"; rs stop out; }
ln -s "$t/outside" "$t/work/link"
rs start vialink link/x --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q "$t/outside/x is outside $HOME and $t/work" <<<"$out" && ok "a link out of both is refused too, by where it leads" \
  || { bad "via a link: exit $rc: $out"; rs stop vialink; }
# the state folder holds every session's records: refused, with what's below it, what's above it, and a link into it
for d in "$HOME/.local/state/remote-session" "$HOME/.local/state/remote-session/x" "$HOME/.local"; do
  rs start st "$d" --mode default --no-remote-control
  [ "$rc" = 5 ] && grep -q "holds remote-session's own records" <<<"$out" && ok "the state folder's ${d#"$HOME"/} is refused (5)" \
    || { bad "state $d: exit $rc: $out"; rs stop st; }
done
ln -s "$HOME/.local/state/remote-session" "$t/work/statelink"
rs start st statelink --mode default --no-remote-control
[ "$rc" = 5 ] && grep -q "$HOME/.local/state/remote-session holds remote-session's own records" <<<"$out" \
  && ok "a link into the state folder is refused, by where it leads" || { bad "state link: exit $rc: $out"; rs stop st; }
rs start abs "$t/work/abs" --mode default --no-remote-control
[ "$rc" = 0 ] && ok "an absolute dir inside it starts" || bad "absolute: exit $rc: $out"
rs stop abs
# a trust root reached through a link (on a Mac, anything under /tmp or /var) or written with a trailing slash is the
# same folder: starts in it run, and trust is recorded under the path claude will see
ln -s "$t/work" "$t/worklink"
REMOTE_SESSION_RUNS=$t/worklink rs start lnk viaroot --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$t/work/viaroot" ] && ok "a trust root reached through a link starts" \
  || bad "linked root: exit $rc: $out"
python3 -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1]))["projects"][sys.argv[2]].get("hasTrustDialogAccepted") else 1)' \
  "$HOME/.claude.json" "$t/work/viaroot" && ok "its trust is recorded under the real path" || bad "linked root: no trust for $t/work/viaroot"
rs stop lnk
REMOTE_SESSION_RUNS=$t/work/ rs start slash slashed --mode default --no-remote-control
[ "$rc" = 0 ] && ok "a trust root with a trailing slash starts" || bad "trailing slash: exit $rc: $out"
rs stop slash
echo "== preflight checks trust where starts run"
rs preflight
grep -q "ok    folder trust accepted for $t/work$" <<<"$out" && ok "on \$REMOTE_SESSION_RUNS, trusted" || bad "preflight trusted: $out"
mkdir -p "$t/other/deep"; REMOTE_SESSION_RUNS=$t/other/deep rs preflight
[ "$rc" != 0 ] && grep -q "FAIL  no folder trust for $t/other/deep:" <<<"$out" && ok "an untrusted one fails" || bad "preflight untrusted: exit $rc: $out"
REMOTE_SESSION_RUNS=$t/work/sub rs preflight
grep -q "ok    folder trust accepted for $t/work/sub$" <<<"$out" && ok "trust on a folder above it counts" || bad "preflight parent: $out"
unset REMOTE_SESSION_RUNS
rs start dflt d --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$HOME/runs/d" ] && ok "unset, it is \$HOME/runs as before" || bad "default: exit $rc: $out"
rs stop dflt


[ ! -e "$t/ssh-called" ] && ok "nothing called ssh" || bad "ssh was called: $(cat "$t/ssh-called")"
rs_summary
