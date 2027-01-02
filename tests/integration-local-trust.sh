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
[ ! -e "$t/trustscreen" ] || { printf 'Do you trust the files in this folder?\\n\\n ❯ 1. Yes, I trust this folder\\n'; exec "$t/sleeper/claude" 600; }
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/sleeper/\${FAKE_NAME:-claude}" 600
EOS2
# a fake codex, so a Codex start that gets past the folder check never runs the host's own: it records that it ran
printf '#!/usr/bin/env bash\necho "codex $*" >> %q\nexit 1\n' "$t/args" > "$t/bin/codex"
chmod +x "$t/bin/ssh" "$t/bin/claude" "$t/bin/codex"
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


echo "== a first start, before the state folder exists"
# first_start <home name> <folder below it> <reason> <label>: a fresh account with nothing under ~/.local; refused with the
# reason, and its .claude.json is left as it was (no trust recorded)
first_start() {
  local h=$t/$1
  mkdir -p "$h/runs"; cp "$h.json" "$h/.claude.json"; cp "$HOME/.bash_profile" "$h/"
  HOME=$h rs start first "$h/$2" --mode default --no-remote-control
  if [ "$rc" = 5 ] && grep -qF -- "$3" <<<"$out" && cmp -s "$h.json" "$h/.claude.json"; then ok "$4"
  else bad "$4: exit $rc: $out"; HOME=$h rs stop first; fi
}
echo '{"hasCompletedOnboarding": true}' > "$t/nomake.json"
mkdir -p "$t/nomake"; : > "$t/nomake/.local"
first_start nomake proj "couldn't make $t/nomake/.local/state/remote-session" "a state folder that can't be made fails the start and trusts nothing"
mkdir "$t/CaseProbe"
if [ -d "$t/caseprobe" ]; then   # a disk that ignores letter case, as a Mac's does by default
  n=0
  for d in .LOCAL/State/Remote-Session .LOCAL .Local/STATE/remote-session/x; do
    n=$((n + 1)); cp "$t/nomake.json" "$t/first$n.json"
    first_start "first$n" "$d" "holds remote-session's own records" "first use: $d is refused and trusts nothing"
  done
else echo "  skip  first use in another letter case: this disk tells cases apart"; fi

export XDG_CONFIG_HOME=$t/xdg
rf=$XDG_CONFIG_HOME/remote-session/runs
mkdir -p "$XDG_CONFIG_HOME/remote-session"
mk() { mkdir -p "$@" && chmod go-w "$@"; }
trusted() { python3 -c 'import json, sys
d = json.load(open(sys.argv[1])); d["projects"].setdefault(sys.argv[2], {})["hasTrustDialogAccepted"] = True
json.dump(d, open(sys.argv[1], "w"))' "$HOME/.claude.json" "$1"; }

echo "== a bad runs file"
mk "$HOME/myruns" "$HOME/.claude/sub" "$HOME/.ssh/sub" "$HOME/.codex/sub" "$XDG_CONFIG_HOME/remote-session/sub" "$HOME/.local/state/remote-session/x" "$HOME/two" "$HOME/gw" "$HOME/ww"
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
for d in .local/state/remote-session .local/state/remote-session/x .local/state .claude .claude/sub .ssh .ssh/sub .codex .codex/sub; do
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

echo "== a git worktree: the main checkout is trusted only when trusted-repos lists it"
# Claude Code keeps trust by the repository's main checkout, not by the worktree's folder. start records that one too only
# for a checkout the host's trusted-repos file lists; otherwise it records the start folder, as before, and says so
export REMOTE_SESSION_RUNS=$t/work
S_DIR=$HOME/.local/state/remote-session P=$HOME/proj
tl=$XDG_CONFIG_HOME/remote-session/trusted-repos
list() { printf '%s\n' "$@" > "$tl"; }
g() { git -c user.name=t -c user.email=t@example.invalid -c protocol.file.allow=always "$@" >/dev/null 2>&1; }
repo() { mkdir -p "$1" && g -C "$1" init && g -C "$1" commit --allow-empty -m a; }
wt() { g -C "$1" worktree add --detach "$2"; }   # wt <checkout> <new worktree>
keep() { cp "$HOME/.claude.json" "$t/before.json"; }
# recorded <folder>...: since keep, exactly these folders gained a trust record
recorded() { python3 -c 'import json, sys
def on(f): return {k for k, v in json.load(open(f))["projects"].items() if v.get("hasTrustDialogAccepted")}
got = sorted(on(sys.argv[2]) - on(sys.argv[1])); want = sorted(sys.argv[3:])
if got != want: print("recorded", got, "want", want)
sys.exit(got != want)' "$t/before.json" "$HOME/.claude.json" "$@"; }
# drop <name>: end a case's session outright. The fake claude never answers /exit, so `rs stop` waits out its 30 s first
drop() { tmux kill-session -t "=rs-$1" 2>/dev/null; }
# the lines start prints for a main checkout it does not trust
said="has no folder trust, and this start runs in a worktree of it"
ask="remote-session: %s $said, so Claude Code may stop to ask."
add() { printf 'To let start trust it, and with it every worktree of that repository, add the line %s to %s on this host; or run claude there once and answer Yes' "$1" "$tl"; }
# line <main>: for an allowed folder that is not listed
line() { printf "$ask %s" "$1" "$(add "$1")"; }
never="start never records trust there (it is the home folder, outside $HOME and $t/work, or holds remote-session's records or a protected folder)"
below="start from a clone in a folder below $HOME or $t/work"
# line_no <main>: for a folder start may never trust
line_no() { printf "$ask %s; run claude there once and answer Yes, or %s" "$1" "$never" "$below"; }
# line_kept <main>: a protected folder; no advice to trust it by hand
line_kept() { printf "$ask %s; %s" "$1" "$never" "$below"; }
line_home() { printf "$ask %s; %s" "$HOME" "$never" "$below"; }
# records <label> <line, or "" for none> <name> <dir> <folders recorded>... -- <start args>...
records() {
  local label=$1 text=$2 n=$3 d=$4 want=() why; shift 4
  while [ "$1" != -- ]; do want+=("$1"); shift; done; shift
  keep; rs start "$n" "$d" --mode default --no-remote-control "$@"
  if [ -n "$text" ]; then [ "$(grep -cxF -- "$text" <<<"$out")" = 1 ] || why="no line: $out"
  else ! grep -qF -- "$said" <<<"$out" || why="a line it should not print: $out"; fi
  ! grep -qF 'start-left' <<<"$out" || why="a start-left line on a start that runs: $out"
  [ "$rc" = 0 ] || why="exit $rc: $out"
  if [ -z "${why:-}" ] && why=$(recorded "${want[@]}"); then ok "$label"; else bad "$label: $why"; fi
  drop "$n"
}

# not listed: no file, or one that holds no line naming the main checkout itself
i=0
for kind in none parent worktree relative comment case; do
  i=$((i + 1)); repo "$P/u$i-m"; wt "$P/u$i-m" "$P/u$i-wt"
  rm -f "$tl"
  case $kind in
    parent) list "$P" ;;
    worktree) list "$P/u$i-wt" ;;
    relative) list "proj/u$i-m" ;;
    comment) list "  # $P/u$i-m" "" ;;
    case) list "$P/U$i-M" ;;
  esac
  records "unlisted ($kind), in a worktree: its own folder only, and the line" "$(line "$P/u$i-m")" "n$i" "$P/u$i-wt" "$P/u$i-wt" --
  records "unlisted ($kind), --workspace: its own folder only, and the line" "$(line "$P/u$i-m")" "w$i" "$P/u$i-m" "$P/u$i-m/.claude/worktrees/w$i" -- --workspace provider-worktree
done
rm -f "$tl"; mkdir "$tl"; repo "$P/dirl"; wt "$P/dirl" "$P/dirl-wt"
records "a list that can't be read counts as no list" "$(line "$P/dirl")" dl "$P/dirl-wt" "$P/dirl-wt" --
! grep -qiE 'is a directory|permission denied' <<<"$out" || bad "the unreadable list printed an error of its own: $out"
rmdir "$tl"
if [ "$(id -u)" = 0 ]; then echo "  skip  a list with no read permission: root reads it anyway"
else
  repo "$P/noread"; wt "$P/noread" "$P/noread-wt"; list "$P/noread"; chmod 000 "$tl"
  records "a list with no read permission counts as no list" "$(line "$P/noread")" nr "$P/noread-wt" "$P/noread-wt" --
  ! grep -qiE 'is a directory|permission denied' <<<"$out" || bad "the list with no read permission printed an error of its own: $out"
  rm -f "$tl"
fi
repo "$P/c"; wt "$P/c" "$P/c-wt"; repo "$P/c#app"; wt "$P/c#app" "$P/c#app-wt"; list "$P/c#app"
records "a # inside a listed path trusts no shorter path" "$(line "$P/c")" h1 "$P/c-wt" "$P/c-wt" --
records "and trusts the path that holds it" "" h2 "$P/c#app-wt" "$P/c#app" "$P/c#app-wt" --

repo "$P/m1"; wt "$P/m1" "$P/m1-wt"; printf '# mine\n\n  %s/  \r\n' "$P/m1" > "$tl"
records "listed (comment, blanks, CR, a trailing slash): the main checkout and the worktree" "" g1 "$P/m1-wt" "$P/m1" "$P/m1-wt" --
repo "$P/m2"; wt "$P/m2" "$P/m2-wt"; mkdir -p "$P/m2-wt/sub"; printf '%s' "$P/m2" > "$tl"
records "listed (no final newline), below a linked worktree's root" "" g2 "$P/m2-wt/sub" "$P/m2" "$P/m2-wt/sub" --
repo "$P/m3"; list "$P/m3"
records "listed, --workspace" "" g3 "$P/m3" "$P/m3" "$P/m3/.claude/worktrees/g3" -- --workspace provider-worktree
repo "$P/m4"; wt "$P/m4" "$P/m4-wt"; list "$P/m4"
records "listed, a base that is itself a linked worktree" "" g4 "$P/m4-wt" "$P/m4" "$P/m4-wt/.claude/worktrees/g4" -- --workspace provider-worktree
repo "$P/m5"; wt "$P/m5" "$P/m5-wt"; ln -s "$P/m5" "$t/m5-link"; list /nowhere "$t/m5-link"
records "listed through a symlink, in a worktree" "" g5 "$P/m5-wt" "$P/m5" "$P/m5-wt" --
repo "$P/m6"; ln -s "$P/m6" "$t/m6-link"; list "$t/m6-link"
records "listed through a symlink, --workspace" "" g6 "$P/m6" "$P/m6" "$P/m6/.claude/worktrees/g6" -- --workspace provider-worktree
rm -f "$tl"
repo "$P/m7"; wt "$P/m7" "$P/m7-wt"; trusted "$P/m7"
records "a main checkout already trusted, no list: nothing printed, nothing more recorded" "" g7 "$P/m7-wt" "$P/m7-wt" --
# only the main checkout's own record, set true, counts as its trust
untrusted() { python3 -c 'import json, sys
d = json.load(open(sys.argv[1])); d["projects"].setdefault(sys.argv[2], {})["hasTrustDialogAccepted"] = False
json.dump(d, open(sys.argv[1], "w"))' "$HOME/.claude.json" "$1"; }
repo "$P/up/m8"; wt "$P/up/m8" "$P/m8-wt"; trusted "$P/up"
records "a record on a folder above the main checkout: the line is still printed" "$(line "$P/up/m8")" g8 "$P/m8-wt" "$P/m8-wt" --
repo "$P/m11"; wt "$P/m11" "$P/m11-wt"; untrusted "$P/m11"
records "a record of false: the line is still printed" "$(line "$P/m11")" g9 "$P/m11-wt" "$P/m11-wt" --
repo "$t/outside/byhand"; wt "$t/outside/byhand" "$P/byhand-wt"; trusted "$t/outside/byhand"; list "$t/outside/byhand"
records "a folder start may not trust, already trusted by hand: starts, nothing printed or recorded for it" "" g10 "$P/byhand-wt" "$P/byhand-wt" --
rm -f "$tl"
repo "$P/m10"; wt "$P/m10" "$P/m10-wt"; ln -s "$P/m10-wt" "$P/m10-link"
records "a linked worktree reached by a link: the real paths" "$(line "$P/m10")" u8 "$P/m10-link" "$P/m10-wt" --

echo "== a main checkout start may never trust no longer refuses the start"
# forbidden <label> <n> <main checkout> <line>: from an allowed linked worktree of it, both ways, listed or not
forbidden() {
  wt "$3" "$P/$2-wt" || bad "$1: couldn't make the fixture worktree"
  rm -f "$tl"
  records "$1, in a worktree" "$4" "${2}a" "$P/$2-wt" "$P/$2-wt" --
  list "$3"
  records "$1, listed, --workspace" "$4" "${2}b" "$P/$2-wt" "$P/$2-wt/.claude/worktrees/${2}b" -- --workspace provider-worktree
  rm -f "$tl"
}
repo "$t/outside/repo"; forbidden "a main checkout outside home and the runs folder" f1 "$t/outside/repo" "$(line_no "$t/outside/repo")"
repo "$S_DIR/repo";     forbidden "a main checkout in the state folder" f2 "$S_DIR/repo" "$(line_kept "$S_DIR/repo")"
repo "$HOME/.local";    forbidden "a main checkout that holds the state folder" f3 "$HOME/.local" "$(line_kept "$HOME/.local")"
records "--workspace with a base that holds the state folder (f3c)" "$(line_kept "$HOME/.local")" f3c "$HOME/.local" "$HOME/.local/.claude/worktrees/f3c" -- --workspace provider-worktree
rm -rf "$HOME/.local/.git" "$HOME/.local/.claude"
repo "$HOME";           forbidden "the home folder as main checkout" f4 "$HOME" "$(line_home)"
list "$HOME"
records "--workspace with the home folder as the base (f4c)" "$(line_home)" f4c "$HOME" "$HOME/.claude/worktrees/f4c" -- --workspace provider-worktree
rm -rf "$HOME/.git" "$HOME/.claude/worktrees"; rm -f "$tl"

echo "== where no main checkout is found, nothing is recorded or printed for one"
g clone --bare "$P/m1" "$P/bare.git"; wt "$P/bare.git" "$P/bare-wt"; list "$P/bare.git"
records "a worktree of a bare repository" "" f5 "$P/bare-wt" "$P/bare-wt" --
# a bare repository kept at x/.git is listed as x, which does hold a .git
g clone --bare "$P/m1" "$P/hidden/.git"; wt "$P/hidden/.git" "$P/hidden-wt"; list "$P/hidden" "$P/hidden/.git"
records "a worktree of a bare repository kept at x/.git" "" f12 "$P/hidden-wt" "$P/hidden-wt" --
list "$P/bare.git"
records "--workspace from a worktree of a bare repository" "" f6 "$P/bare-wt" "$P/bare-wt/.claude/worktrees/f6" -- --workspace provider-worktree
rm -f "$tl"
mkdir -p "$P/broken"; echo "gitdir: $t/nowhere" > "$P/broken/.git"
records "a damaged .git file" "" f7 "$P/broken" "$P/broken" --
mkdir -p "$P/broken/sub"
records "a folder below a damaged .git file" "" f9 "$P/broken/sub" "$P/broken/sub" --
# refuses <label> <name> <dir> <text the refusal holds> <start args>...: exit 5, and nothing is made
refuses() {
  local label=$1 n=$2 d=$3 text=$4; shift 4
  keep; rm -f "$t/args"; rs start "$n" "$d" --mode default --no-remote-control "$@"
  if [ "$rc" = 5 ] && grep -qF -- "$text" <<<"$out" && grep -qF "start-left: none" <<<"$out" && cmp -s "$t/before.json" "$HOME/.claude.json" &&
    [ ! -e "$t/args" ] && [ ! -e "$S_DIR/$n.workspace" ] && [ ! -e "$d/.claude/worktrees/$n" ] && ! tmux has-session -t "=rs-$n" 2>/dev/null
  then ok "$label: refused (5), nothing made"; else bad "$label: exit $rc: $out"; drop "$n"; fi
}
refuses "--workspace from a damaged .git file" f8 "$P/broken" "(git: fatal:" --workspace provider-worktree
refuses "a Codex --workspace start keeps its old message" f10 "$P/broken" "no single base clone" --cli codex --workspace provider-worktree
grep -qF "(git:" <<<"$out" && bad "the Codex refusal gained git's reason"
repo "$P/new
line"; wt "$P/new
line" "$P/nl-wt"
records "a main checkout path with a newline, not cut short" "" f11 "$P/nl-wt" "$P/nl-wt" --
repo "$P/subsrc"; repo "$P/super2"; g -C "$P/super2" submodule add "$P/subsrc" sm; g -C "$P/super2" commit -m sm
wt "$P/super2/sm" "$P/smwt"; list "$P/super2/.git/modules/sm" "$P/super2/sm"
records "a worktree of a submodule: git's first entry is a git dir" "" u6 "$P/smwt" "$P/smwt" --
g init --separate-git-dir="$P/sep.git" "$P/sepco"; g -C "$P/sepco" commit --allow-empty -m a; wt "$P/sepco" "$P/sep-wt"; list "$P/sep.git" "$P/sepco"
records "a worktree of a repository with a separate git dir" "" u9 "$P/sep-wt" "$P/sep-wt" --
rm -f "$tl"

echo "== Claude Code asks anyway: the failure says how to allow the folder"
# stops <label> <name> <dir> <the whole failure line>: the fake shows the trust question; exit 5 and the session is ended
stops() {
  : > "$t/trustscreen"; rs start "$2" "$3" --mode default --no-remote-control; rm -f "$t/trustscreen"
  if [ "$rc" = 5 ] && [ "$(grep -cxF -- "$4" <<<"$out")" = 1 ] && ! tmux has-session -t "=rs-$2" 2>/dev/null
  then ok "$1"; else bad "$1: exit $rc: $out"; drop "$2"; fi
}
asked="remote-session: stopped at a folder-trust prompt"
repo "$P/q1"; wt "$P/q1" "$P/q1-wt"
stops "unlisted: the advice" q1 "$P/q1-wt" "$asked: $P/q1 has no folder trust. $(add "$P/q1")"
repo "$P/q2"; wt "$P/q2" "$P/q2-wt"; trusted "$P/q2"
stops "a main checkout already trusted: run preflight" q2 "$P/q2-wt" "$asked (run preflight)"
repo "$P/q3"; wt "$P/q3" "$P/q3-wt"; list "$P/q3"
stops "listed, so this start trusted it: run preflight" q3 "$P/q3-wt" "$asked (run preflight)"
rm -f "$tl"
repo "$t/outside/q5"; wt "$t/outside/q5" "$P/q5-wt"
stops "a main checkout start may never trust: advice that doesn't name the list" q5 "$P/q5-wt" \
  "$asked: $t/outside/q5 has no folder trust. $never; run claude there once and answer Yes, or $below"
mkdir -p "$P/q4"
stops "a plain folder: run preflight" q4 "$P/q4" "$asked (run preflight)"
g clone --bare "$P/m1" "$P/bare2.git"; wt "$P/bare2.git" "$P/q6-wt"
stops "a worktree with no main checkout: run preflight" q6 "$P/q6-wt" "$asked (run preflight)"

echo "== another letter case names the same folder where the disk ignores case"
mkdir -p "$S_DIR/sub" "$t/Case"
if [ "$t/case" -ef "$t/Case" ]; then
  state="holds remote-session's own records"
  refuses "the state folder, typed in other case" c1 "$HOME/.LOCAL/state/remote-session" "$state"
  refuses "an existing folder below it, in other case" c2 "$HOME/.local/STATE/remote-session/sub" "$state"
  refuses "a folder below it that doesn't exist, in other case" c3 "$HOME/.local/state/REMOTE-SESSION/new" "$state"
  refuses "a folder above it, in other case" c4 "$HOME/.LOCAL" "$state"
  refuses "the home folder, typed in other case" c5 "$t/HOME" "is the home folder"
  refuses "a Codex start in the state folder, in other case" c6 "$HOME/.LOCAL/state/remote-session" "$state" --cli codex
  # git prints the .git file's own spelling, so the main checkout arrives in other case
  repo "$HOME/.local"; wt "$HOME/.local" "$P/c7-wt"
  echo "gitdir: $HOME/.LOCAL/.git/worktrees/c7-wt" > "$P/c7-wt/.git"
  # with start-trusted-repos the start goes on and nothing is recorded for that main checkout, listed or not: it is never trusted
  rm -f "$tl"
  records "a main checkout that holds the state folder under another spelling: its own folder only, and the line" "$(line_kept "$HOME/.LOCAL")" c7 "$P/c7-wt" "$P/c7-wt" --
  wt "$HOME/.local" "$P/c9-wt"; echo "gitdir: $HOME/.LOCAL/.git/worktrees/c9-wt" > "$P/c9-wt/.git"   # c7 trusted c7-wt, which would hide a record for it
  list "$HOME/.LOCAL"
  records "and the same when it is listed" "$(line_kept "$HOME/.LOCAL")" c9 "$P/c9-wt" "$P/c9-wt" --
  rm -f "$tl"
  rm -rf "$HOME/.local/.git" "$HOME/.local/.claude"
  echo "  skip (the disk ignores case): a folder that differs from the state folder only by case"
else
  echo "  skip (the disk tells case apart): the state folder, the home folder and a main checkout in other case"
  records "a folder that differs from the state folder only by case starts" "" c8 "$HOME/.local/state/Remote-Session" \
    "$HOME/.local/state/Remote-Session" --
fi

echo "== and everything else records what it did before"
g clone "$P/m1" "$P/clone"; mkdir -p "$P/clone/sub"
records "a plain clone" "" u1 "$P/clone" "$P/clone" --
g clone "$P/m1" "$P/clone2"; mkdir -p "$P/clone2/sub"   # u1 trusted clone, which would hide a record for it
records "a folder below a plain clone's root, and not the clone" "" u2 "$P/clone2/sub" "$P/clone2/sub" --
repo "$P/super"; g -C "$P/super" submodule add "$P/subsrc" sm; g -C "$P/super" commit -m sm
records "a submodule" "" u3 "$P/super/sm" "$P/super/sm" --
records "a folder that does not exist yet" "" u4 "$P/newdir" "$P/newdir" --
mkdir -p "$P/norepo"
records "a folder outside any repository" "" u7 "$P/norepo" "$P/norepo" --
# a host with no git: a PATH of links to every tool but git, and a bash that reads no login profile (a profile would put it back)
mkdir -p "$t/nogit"
for d in $(tr ':' ' ' <<<"$PATH"); do
  for f in "$d"/*; do n=${f##*/}; case $n in git|bash|claude) continue ;; esac; [ -e "$t/nogit/$n" ] || ln -s "$f" "$t/nogit/$n" 2>/dev/null; done
done
rm -f "$t/nogit/claude" "$t/nogit/bash"   # never write through a link; claude is the fake in $t/bin
# shellcheck disable=SC2016
printf '#!%s\ncase "${1:-}" in -lc) shift; set -- -c "$@" ;; esac\nexec %s --noprofile --norc "$@"\n' "$(command -v bash)" "$(command -v bash)" > "$t/nogit/bash"; chmod +x "$t/nogit/bash"
repo "$P/m9"; wt "$P/m9" "$P/m9-wt"
keep; out=$(PATH=$t/bin:$t/nogit "$t/nogit/bash" "$here/remote-session" start u5 "$P/m9-wt" --mode default --no-remote-control 2>&1); rc=$?
if [ "$rc" = 0 ] && why=$(recorded "$P/m9-wt"); then ok "a host with no git records what it did before"; else bad "no git: exit $rc: ${why:-$out}"; fi
drop u5

[ ! -e "$t/ssh-called" ] && ok "nothing called ssh" || bad "ssh was called: $(cat "$t/ssh-called")"
echo "== protected folders"
export XDG_CONFIG_HOME=$HOME/.config
tl=$XDG_CONFIG_HOME/remote-session/trusted-repos
rc_dir=$XDG_CONFIG_HOME/remote-session
mk "$HOME/.ssh/sub" "$HOME/.codex/sessions/x" "$rc_dir" "$XDG_CONFIG_HOME/other" "$HOME/.claude/sub"
rm -f "$tl" "$rc_dir/runs"
# shut <label> <folder> <named>: neither CLI starts there, the protected folder is named, and no trust is recorded
shut() {
  local cli flags why=""
  for cli in claude codex; do
    flags=(--mode default --no-remote-control); [ "$cli" != codex ] || flags=(--cli codex --mode auto)
    rm -f "$t/args"; keep
    rs start shut "$2" "${flags[@]}"
    [ "$rc" = 5 ] && grep -qF -- "$3" <<<"$out" || why="$cli: exit $rc: $out"
    [ ! -e "$t/args" ] || why="$cli ran"
    cmp -s "$t/before.json" "$HOME/.claude.json" || why="$cli: .claude.json changed"
    drop shut
  done
  if [ -z "$why" ]; then ok "$1: refused for Claude and Codex"; else bad "$1: $why"; fi
}
shut "the ssh folder" "$HOME/.ssh" "$HOME/.ssh"
shut "a folder in the ssh folder" "$HOME/.ssh/sub" "$HOME/.ssh"
shut "the codex folder" "$HOME/.codex" "$HOME/.codex"
shut "a folder in the codex folder" "$HOME/.codex/sessions/x" "$HOME/.codex"
shut "the config folder" "$rc_dir" "$rc_dir"
shut "the folder above the config folder" "$XDG_CONFIG_HOME" "$rc_dir"
ln -s "$HOME/.codex/sessions" "$HOME/.codex/worktrees"
shut "worktrees as a link to sessions" "$HOME/.codex/worktrees/x" "$HOME/.codex"
rm "$HOME/.codex/worktrees"; mk "$HOME/.codex/worktrees/a/b"
shut "the codex worktrees folder itself" "$HOME/.codex/worktrees" "$HOME/.codex"
ln -s "$HOME/.ssh" "$HOME/.codex/worktrees/out"
shut "a link in worktrees that leads to the ssh folder" "$HOME/.codex/worktrees/out" "$HOME/.ssh"
# still allowed
repo "$P/own"
for d in "$XDG_CONFIG_HOME/other" "$HOME/.claude/sub" "$P/own/.claude/worktrees/w" "$HOME/.codex/worktrees/a/b"; do
  mkdir -p "$d"; rs start open "$d" --mode default --no-remote-control
  if [ "$rc" = 0 ]; then ok "starts as before in ${d#"$HOME"/}"; else bad "allowed ${d#"$HOME"/}: exit $rc: $out"; fi
  drop open
done
repo "$HOME/.ssh/repo"; wt "$HOME/.ssh/repo" "$P/pm-wt"; list "$HOME/.ssh/repo"
keep; rs start pm "$P/pm-wt" --mode default --no-remote-control
if [ "$rc" = 0 ] && recorded "$P/pm-wt" && grep -qF 'never records trust there' <<<"$out" && ! grep -qF 'answer Yes' <<<"$out"; then
  ok "a protected main checkout that is listed gets no trust, and no advice to give it"
else bad "protected main checkout: exit $rc: $out"; fi
drop pm
mk "$HOME/.codex/worktrees/keys"; rm -rf "$HOME/.ssh"; ln -s "$HOME/.codex/worktrees/keys" "$HOME/.ssh"
shut "the ssh folder as a link into worktrees" "$HOME/.codex/worktrees/keys" "a protected folder"
rm -f "$tl" "$HOME/.ssh"
rs_summary
