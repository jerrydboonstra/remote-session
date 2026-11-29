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
grep -qF "fix: as this account, run \`claude\` once in $t/other/deep in a plain terminal (make the folder if it is missing), answer Yes to trusting it, then type /exit" <<<"$out" \
  && ok "the trust FAIL line names its fix" || bad "no fix on the trust line: $out"
cp "$HOME/.claude.json" "$t/claude.json.kept"
printf '{"projects": {"%s/work": {"hasTrustDialogAccepted": true}}}\n' "$t" > "$HOME/.claude.json"
rs preflight
[ "$rc" != 0 ] && grep "FAIL  onboarding not done:" <<<"$out" | grep -qF "fix: as this account, run \`claude\` once in $t/work in a plain terminal (make the folder if it is missing) and finish the first-run screens" \
  && ok "the onboarding FAIL line names its fix" || bad "no fix on the onboarding line: exit $rc: $out"
cp "$t/claude.json.kept" "$HOME/.claude.json"
mkdir -p "$t/althome"; echo '{}' > "$t/althome/.claude.json"
rs preflight --home "$t/althome"
[ "$(grep -cF "fix: with HOME set to $t/althome (as its owner, if that is another account), run \`claude\` once in $t/althome/runs " <<<"$out")" = 2 ] \
  && ok "with --home, both fixes say to set HOME to it" || bad "--home fixes: exit $rc: $out"
REMOTE_SESSION_RUNS=$t/work/sub rs preflight
grep -q "ok    folder trust accepted for $t/work/sub$" <<<"$out" && ok "trust on a folder above it counts" || bad "preflight parent: $out"
unset REMOTE_SESSION_RUNS
rs start dflt d --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$HOME/runs/d" ] && ok "unset, it is \$HOME/runs as before" || bad "default: exit $rc: $out"
rs stop dflt


export XDG_CONFIG_HOME=$t/xdg
rf=$XDG_CONFIG_HOME/remote-session/runs
mkdir -p "$XDG_CONFIG_HOME/remote-session"
mk() { mkdir -p "$@" && chmod go-w "$@"; }
trusted() { python3 -c 'import json, sys
d = json.load(open(sys.argv[1])); d["projects"].setdefault(sys.argv[2], {})["hasTrustDialogAccepted"] = True
json.dump(d, open(sys.argv[1], "w"))' "$HOME/.claude.json" "$1"; }

echo "== a bad runs file"
mk "$HOME/myruns" "$HOME/.claude/sub" "$HOME/.ssh/sub" "$XDG_CONFIG_HOME/remote-session/sub" "$HOME/.local/state/remote-session/x" "$HOME/two" "$HOME/gw" "$HOME/ww"
chmod g+w "$HOME/gw"; chmod o+w "$HOME/ww"
ln -s "$HOME" "$t/homelink"; ln -s "$HOME/.ssh" "$HOME/sshlink"; ln -s / "$t/rootlink"
: > "$HOME/afile"
# refused <label> <reason> <file text> [command]...: preflight, start and any further command exit 5 naming the file and
# the reason, and nothing is started
refused() {
  local label=$1 why=$2 c
  printf '%b' "$3" > "$rf"
  rm -f "$t/args"
  for c in "preflight" "start bad d --mode default --no-remote-control" "${@:4}"; do
    # shellcheck disable=SC2086
    rs $c
    [ "$rc" = 5 ] && grep -qF "remote-session: runs file $rf: " <<<"$out" && grep -qF -- "$why" <<<"$out" \
      || { bad "$label: ${c%% *}: exit $rc: $out"; rs stop bad; return; }
  done
  [ ! -e "$t/args" ] && ! tmux has-session -t =rs-bad 2>/dev/null && ok "$label: refused (5), nothing started" || bad "$label: something started"
}
refused "two paths" "more than one path" "$HOME/myruns\n$HOME/two\n" \
  "start bad $HOME/proj/abs --mode default --no-remote-control" "cloud badc rel --model haiku hello"
refused "only comments" "names no path" "# nothing\n\n"
refused "a relative path" "not an absolute path" "myruns\n"
refused "~ alone" "not an absolute path" "~\n"
refused "~user" "not an absolute path" "~nobody/runs\n"
refused "a missing folder" "not an existing folder" "$HOME/none\n"
refused "a plain file" "not an existing folder" "$HOME/afile\n"
refused "/" "is the filesystem root" "/\n"
refused "a link to /" "is the filesystem root" "$t/rootlink\n"
refused "the home folder" "is the home folder" "$HOME\n"
refused "~/" "is the home folder" "~/\n"
refused "a link to home" "is the home folder" "$t/homelink\n"
for d in .local/state/remote-session .local/state/remote-session/x .local/state .claude .claude/sub .ssh .ssh/sub; do
  refused "~/$d" "may not be, hold or sit in" "~/$d\n"
done
refused "a link to ~/.ssh" "may not be, hold or sit in" "$HOME/sshlink\n"
for d in "$XDG_CONFIG_HOME/remote-session" "$XDG_CONFIG_HOME/remote-session/sub" "$XDG_CONFIG_HOME"; do
  refused "the config folder: ${d#"$t"/}" "may not be, hold or sit in" "$d\n"
done
ln -s "$HOME/.local/state/remote-session" "$HOME/statelink"; ln -s "$XDG_CONFIG_HOME/remote-session" "$HOME/rcflink"
for d in statelink rcflink; do refused "a link: $d" "may not be, hold or sit in" "$HOME/$d\n"; done
if [ -d "$HOME/.SSH" ]; then   # a disk that ignores letter case, as a Mac's does by default
  mk "$HOME/.local"
  for d in .SSH .Claude/sub .LOCAL; do refused "another letter case: $d" "may not be, hold or sit in" "$HOME/$d\n"; done
else echo "  skip  another letter case: this disk tells cases apart"; fi
refused "a folder above home" "may not be, hold or sit in" "$t\n"
refused "group-writable" "group- or world-writable" "$HOME/gw\n"
refused "world-writable" "group- or world-writable" "$HOME/ww\n"
if [ "$(id -u)" = 0 ]; then echo "  skip  another account's folder: root owns /usr"
else refused "another account's folder" "not owned by this account" "/usr\n"; fi
rm -f "$rf"; mkdir "$rf"
rs preflight
[ "$rc" = 5 ] && grep -qF "remote-session: runs file $rf: " <<<"$out" && ok "a runs file that can't be read is refused" || bad "unreadable runs file: exit $rc: $out"
rmdir "$rf"

echo "== a bad runs file strands no running session"
rs start live d --mode default --no-remote-control
[ "$rc" = 0 ] || bad "start before the bad file: exit $rc: $out"
printf 'relative\n' > "$rf"
rs idle live
! grep -q 'runs file' <<<"$out" && [ "$rc" != 5 ] && ok "idle works" || bad "idle with a bad file: exit $rc: $out"
rs list
[ "$rc" = 0 ] && ! grep -q 'runs file' <<<"$out" && ok "list works" || bad "list with a bad file: exit $rc: $out"
rs stop live
[ "$rc" = 0 ] && ! tmux has-session -t =rs-live 2>/dev/null && ok "stop works" || bad "stop with a bad file: exit $rc: $out"
mk "$t/otherhome"; echo '{"hasCompletedOnboarding": true}' > "$t/otherhome/.claude.json"
rs preflight --home "$t/otherhome"
! grep -q 'runs file' <<<"$out" && grep -qF "$t/otherhome/runs" <<<"$out" && ok "another account's preflight keeps <home>/runs and reads no runs file" || bad "other home: exit $rc: $out"
rm -f "$rf"

echo "== the host's runs file"
mk "$HOME/myruns" "$t/else where #1"
trusted "$HOME/myruns"
printf '# where sessions run\n\n  ~/myruns  \r\n' > "$rf"
rs preflight
grep -q "ok    folder trust accepted for $HOME/myruns$" <<<"$out" && ok "preflight checks trust on the folder the file names (~/, comments, blanks, CR)" || bad "runs file preflight: exit $rc: $out"
rs preflight --home "$HOME/"
grep -q "ok    folder trust accepted for $HOME/myruns$" <<<"$out" && ok "--home naming this account another way reads the file too" || bad "own home, trailing slash: exit $rc: $out"
rs start rf1 d --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$HOME/myruns/d" ] && ok "start resolves a relative dir under it" || bad "runs file start: exit $rc: $out"
rs stop rf1
rs cloud rfc rel --model haiku hello
[ "$rc" = 5 ] && grep -q "$HOME/myruns/rel is not a git checkout" <<<"$out" && ok "and so does cloud" || bad "runs file cloud: exit $rc: $out"
printf '%s\n' "$t/else where #1" > "$rf"
rs preflight
[ "$rc" != 0 ] && grep -q "FAIL  no folder trust for $t/else where #1:" <<<"$out" && ok "an absolute path outside home, with spaces and a #, is one path" || bad "runs file absolute: exit $rc: $out"
rm -f "$t/args"; REMOTE_SESSION_RUNS=$t/work rs start rf2 envwins --mode default --no-remote-control
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$t/work/envwins" ] && ok "\$REMOTE_SESSION_RUNS wins over the file" || bad "env over file: exit $rc: $out"
rs stop rf2
printf '/no/such/folder\n' > "$rf"
REMOTE_SESSION_RUNS=$t/work rs preflight
grep -q "ok    folder trust accepted for $t/work$" <<<"$out" && ok "with the variable set, a bad file is not read" || bad "env with bad file: exit $rc: $out"
rm -f "$rf"
rs preflight
grep -q "folder trust accepted for $HOME/runs$\|no folder trust for $HOME/runs:" <<<"$out" && ok "no file: \$HOME/runs" || bad "no file: exit $rc: $out"
rm -f "$rf"

[ ! -e "$t/ssh-called" ] && ok "nothing called ssh" || bad "ssh was called: $(cat "$t/ssh-called")"
rs_summary
