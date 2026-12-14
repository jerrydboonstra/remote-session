#!/usr/bin/env bash
# functional-workspace.sh: the workspace and clean commands and start --workspace provider-worktree, in local mode: a
# session's folder is a git worktree of a base clone listed in the host's `bases` file (or named by an absolute path),
# found from a repo URL in any of its forms. A base is cloned from a throwaway bare repo under the test's own HOME, so
# refs/remotes/origin/HEAD is set. A fake claude runs in a throwaway tmux server; a fake ssh fails the test if anything
# calls it. Runs offline, on Linux or a Mac. Usage: tests/functional-workspace.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
command -v git >/dev/null 2>&1 || { echo "needs git"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL REMOTE_SESSION_WORKSPACE XDG_CONFIG_HOME
export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
export REMOTE_SESSION_RUNS=$t/work GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
st=$HOME/.local/state/remote-session; conf=$HOME/.config/remote-session
mkdir -p "$HOME/runs" "$t/work" "$st" "$t/bin" "$conf"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
echo '{"hasCompletedOnboarding": true, "projects": {}}' > "$HOME/.claude.json"
printf '#!/usr/bin/env bash\necho "ssh $*" >> %q\nexit 255\n' "$t/ssh-called" > "$t/bin/ssh"
rs_claude_copy sleep "$t/sleeper/claude"
rs_fake_claude "$t/bin/claude" <<EOS2
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true}'; exit ;; -p) echo OK; exit ;; esac
{ pwd; printf '%s\n' "\$@"; } > "$t/args"
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
printf '❯ \n\n  ⏸ manual mode on\n'
exec "$t/sleeper/claude" 600
EOS2
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() {
  [ "${1:-}" != start ] || rm -f "$t/args"
  out=$("$here/remote-session" "$@" 2>"$t/err"); rc=$?; err=$(cat "$t/err")
  if [ "${1:-}" = start ] && [ "$rc" = 0 ]; then for i in $(seq 1 40); do [ -s "$t/args" ] && break; sleep 0.25; done; fi   # poll
}

# the repo: a bare origin at .../o/r.git, and a base clone under $HOME/proj (start_dir_ok accepts folders under HOME)
mkdir -p "$t/remotes/o" "$HOME/proj"
git init -q --bare -b main "$t/remotes/o/r.git"
git clone -q "$t/remotes/o/r.git" "$t/seed" 2>/dev/null
( cd "$t/seed" && git checkout -q -b main && echo hi > f && printf '.claude/worktrees/\n' > .gitignore && git add f .gitignore && git commit -qm one && git push -q origin main )
git clone -q "$t/remotes/o/r.git" "$HOME/proj/r"
base=$(cd "$HOME/proj/r" && pwd -P)
# origin moves on after the base was cloned: only a fetch, and a start at refs/remotes/origin/HEAD, reaches this commit
( cd "$t/seed" && echo two > f && git commit -qam two && git push -q origin main )
printf '# bases\n%s\n' "$base" > "$conf/bases"
oldtip=$(git -C "$base" rev-parse origin/HEAD); tip=$(git -C "$t/seed" rev-parse HEAD)
[ "$oldtip" != "$tip" ] || { echo "the test's own setup: origin did not move"; exit 2; }

echo "== workspace <session> <main> prints the path and makes nothing"
for u in https://github.com/o/r git@github.com:o/r.git ssh://git@github-r/o/r.git/ https://github.com/o/r.git; do
  rs workspace s1 "$u"
  [ "$rc" = 0 ] && [ "$out" = "$base/.claude/worktrees/s1" ] && ok "$u -> the base's worktree path" || bad "workspace $u: exit $rc: $out / $err"
done
[ ! -e "$base/.claude" ] && ok "workspace created nothing" || bad "workspace made $base/.claude"
rs workspace s1 https://github.com/o/other
[ "$rc" = 5 ] && [ -z "$out" ] && [ -n "$err" ] && ok "no base: nothing on stdout, a reason on stderr, exit 5" || bad "no match: exit $rc: out=$out err=$err"
git clone -q "$t/remotes/o/r.git" "$HOME/proj/r2"; printf '%s\n' "$HOME/proj/r2" >> "$conf/bases"
rs workspace s1 https://github.com/o/r
[ "$rc" = 5 ] && [ -z "$out" ] && ok "two bases match: no base, exit 5" || bad "two matches: exit $rc: $out"
printf '# bases\n%s\n' "$base" > "$conf/bases"; rm -rf "$HOME/proj/r2"

echo "== start --workspace provider-worktree"
rs start s1 https://github.com/o/r --mode default --workspace provider-worktree
wt=$base/.claude/worktrees/s1
[ "$rc" = 0 ] && [ -d "$wt" ] && ok "start made the worktree" || bad "start: exit $rc: $out / $err"
rs_wait_file "$st/s1.events" 5
[ "$(head -1 "$t/args" 2>/dev/null)" = "$wt" ] && ok "the session's pane came up in the worktree" || bad "claude ran in: $(head -1 "$t/args" 2>/dev/null)"
[ "$(git -C "$wt" rev-parse HEAD 2>/dev/null)" = "$tip" ] && ! git -C "$wt" symbolic-ref -q HEAD >/dev/null 2>&1 \
  && ok "detached at the remote default branch's new commit: start fetched, and used refs/remotes/origin/HEAD, not the base's own HEAD" \
  || bad "HEAD is $(git -C "$wt" rev-parse HEAD 2>&1), not the detached remote tip $tip"
[ "$(git -C "$base" rev-parse HEAD)" = "$oldtip" ] && ok "the base's own checkout was not moved" || bad "the base moved"
grep -q 'not ignored' <<<"$err" && bad "a base that ignores .claude/worktrees/ got the warning" || ok "no ignore warning for a base that ignores it"
[ "$(cat "$st/s1.workspace" 2>/dev/null)" = "$wt"$'\t'"$base" ] && ok "the .workspace record holds the worktree and its base" || bad "record: $(cat "$st/s1.workspace" 2>&1)"
rs start s1 https://github.com/o/r --mode default --workspace provider-worktree
[ "$rc" = 5 ] && ok "a second start while it runs is refused" || bad "second start: exit $rc"
rs clean "$wt"
[ "$rc" = 5 ] && grep -q "^kept $wt: session s1 is running in it" <<<"$out" && [ -d "$wt" ] && ok "clean keeps a worktree whose session runs, and says the session is why" || bad "clean while running: exit $rc: $out"
rs stop s1
rs start s1 https://github.com/o/r --mode default --workspace provider-worktree
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$wt" ] && ok "a start after stop reuses the folder" || bad "restart: exit $rc: $out / $err"
rs stop s1
rs start nb https://github.com/o/nobase --mode default --workspace provider-worktree
[ "$rc" = 5 ] && [ ! -e "$base/.claude/worktrees/nb" ] && ok "a URL matching no base fails with exit 5 and makes no folder" || bad "no base: exit $rc: $out / $err"
[ ! -e "$t/ssh-called" ] && ok "no ssh anywhere" || bad "ssh was called"
rs start x https://github.com/o/r --mode default --workspace bogus
[ "$rc" = 64 ] && ok "any kind but provider-worktree is a usage error (64)" || bad "bogus kind: exit $rc"

echo "== start_dir_ok applies to the worktree path: a base outside HOME is refused and nothing is made"
git clone -q "$t/remotes/o/r.git" "$t/outside-r"
rs start od "$t/outside-r" --mode default --workspace provider-worktree
[ "$rc" = 5 ] && [ ! -e "$t/outside-r/.claude" ] && [ ! -e "$st/od.workspace" ] && ok "refused (5), no worktree and no record" || bad "outside HOME: exit $rc: $out / $err"

echo "== clean"
branches=$(git -C "$base" branch --list | sort)
echo dirty > "$wt/untracked"
rs clean "$wt"
[ "$rc" = 5 ] && grep -q "^kept $wt: it has uncommitted edits or untracked files" <<<"$out" && [ -d "$wt" ] && ok "an untracked file keeps it, and says so" || bad "untracked: exit $rc: $out"
rm "$wt/untracked"
echo changed > "$wt/f"
rs clean "$wt"
[ "$rc" = 5 ] && grep -q "^kept $wt: it has uncommitted edits or untracked files" <<<"$out" && [ -d "$wt" ] && ok "an edit to a tracked file keeps it" || bad "tracked edit: exit $rc: $out"
git -C "$wt" checkout -q -- f
( cd "$wt" && exec "$t/sleeper/claude" 600 ) </dev/null >/dev/null 2>&1 &
holder=$!
wtp=$(cd "$wt" && pwd -P); seen=0
for i in $(seq 1 20); do
  [[ $(readlink /proc/$holder/cwd 2>/dev/null) == "$wtp" ]] && { seen=1; break; }
  lsof -a -p $holder -d cwd -Fn 2>/dev/null | grep -qxF "n$wtp" && { seen=1; break; }
  sleep 0.25; done   # poll
[ "$seen" = 1 ] && ok "the holder is seen with its working directory in the folder before clean runs" || bad "the holder never showed up in $wtp, so the next check proves nothing"
rs clean "$wt"
[ "$rc" = 5 ] && grep -q "^kept $wt: a process is in it" <<<"$out" && [ -d "$wt" ] && ok "a process with its working directory in the folder keeps it" || bad "process in folder: exit $rc: $out"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
( cd "$wt" && echo more > g && git add g && git commit -qm local )
rs clean "$wt"
[ "$rc" = 5 ] && grep -q "^kept $wt: HEAD or its reflog holds commits no remote branch has" <<<"$out" && [ -d "$wt" ] && ok "a commit no remote branch has keeps it, and says so" || bad "unpushed: exit $rc: $out"
# the session moves HEAD away: the commit is now only in the worktree's HEAD reflog, which remove would delete
git -C "$wt" checkout -q --detach "$tip"
rs clean "$wt"
[ "$rc" = 5 ] && grep -q "^kept $wt: HEAD or its reflog holds commits no remote branch has" <<<"$out" && [ -d "$wt" ] && ok "a commit only HEAD's reflog has keeps it" || bad "reflog-only commit: exit $rc: $out"
if [ "$(id -u)" != 0 ]; then  # root reads it anyway
  log=$(git -C "$wt" rev-parse --absolute-git-dir)/logs/HEAD
  chmod 000 "$log"
  rs clean "$wt"
  [ "$rc" = 5 ] && grep -q "^kept $wt: can't tell if HEAD or its reflog holds" <<<"$out" && [ -d "$wt" ] && ok "an unreadable HEAD reflog keeps it" || bad "unreadable reflog: exit $rc: $out / $err"
  chmod 600 "$log" 2>/dev/null
fi
git -C "$wt" reflog expire --expire-unreachable=now --all
rs clean "$wt"
[ "$rc" = 0 ] && [ "$out" = "removed $wt" ] && [ ! -e "$wt" ] && ok "a clean, stopped worktree is removed" || bad "clean: exit $rc: $out / $err"
[ "$(git -C "$base" branch --list | sort)" = "$branches" ] && ok "the base's branch list is unchanged" || bad "branches changed"
[ ! -e "$st/s1.workspace" ] && ok "the record is gone" || bad "record left behind"
git -C "$base" worktree list | grep -q "$wt" && bad "git still lists the worktree" || ok "git no longer lists it"
rs clean "$wt"
[ "$rc" = 0 ] && [ "$out" = "removed $wt: already gone" ] && ok "a second clean exits 0: already gone" || bad "second clean: exit $rc: $out"
echo "== the lsof branch, reached on any host by RS_CLEAN_NO_PROC=1 and a fake lsof first on PATH"
mkdir -p "$t/fakebin"
printf '#!/usr/bin/env bash\necho "$*" > %q\n[ ! -f %q ] || cat %q\nexit "${FAKE_LSOF_RC:-0}"\n' "$t/fake-lsof-args" "$t/fake-lsof-out" "$t/fake-lsof-out" > "$t/fakebin/lsof"
chmod +x "$t/fakebin/lsof"
rsl() { rm -f "$t/fake-lsof-out"; [ -z "${2:-}" ] || printf '%b' "$2" > "$t/fake-lsof-out"; FAKE_LSOF_RC=$1 RS_CLEAN_NO_PROC=1 PATH=$t/fakebin:$PATH rs clean "$3"; }
rs start s2 https://github.com/o/r --mode default --workspace provider-worktree
rs stop s2
wt2=$base/.claude/worktrees/s2
wt2p=$(cd "$wt2" && pwd -P)
rsl 1 "p4242\nfcwd\nn$wt2p/sub\n" "$wt2"
[ "$rc" = 5 ] && grep -q "^kept $wt2: a process is in it" <<<"$out" && [ -d "$wt2" ] && ok "lsof lists a cwd inside the folder but exits 1: kept, exit 5" || bad "lsof cwd inside: exit $rc: $out"
[ "$(cat "$t/fake-lsof-args" 2>/dev/null)" = "-a -d cwd -Fn" ] && ok "clean asks lsof for every process's working directory (-a -d cwd -Fn)" || bad "lsof was called as: $(cat "$t/fake-lsof-args" 2>/dev/null)"
rsl 1 "p4243\nfcwd\nn$wt2p\n" "$wt2"
[ "$rc" = 5 ] && grep -q "^kept $wt2: a process is in it" <<<"$out" && [ -d "$wt2" ] && ok "lsof lists the folder itself as a cwd: kept" || bad "lsof cwd is the folder: exit $rc: $out"
rsl 1 "" "$wt2"
[ "$rc" = 5 ] && grep -q "^kept $wt2: can't tell if a process is in it" <<<"$out" && [ -d "$wt2" ] && ok "lsof prints nothing: kept, can't tell" || bad "lsof silent: exit $rc: $out"
rsl 1 "p1\nfcwd\nn/elsewhere\nn${wt2p}x\n" "$wt2"
[ "$rc" = 0 ] && [ "$out" = "removed $wt2" ] && [ ! -e "$wt2" ] && ok "lsof lists cwds, none in the folder (a sibling with the same prefix included): removed" || bad "lsof none inside: exit $rc: $out"
rs clean "$t/work"
[ "$rc" = 5 ] && [ -d "$t/work" ] && ok "a path no record or base names is refused (5) and left in place" || bad "stray path: exit $rc: $out"

echo "== a worktree folder deleted by hand leaves a registration; the next start prunes it and goes on"
rs start pr https://github.com/o/r --mode default --workspace provider-worktree
rs stop pr
rm -rf "$base/.claude/worktrees/pr"
rs start pr https://github.com/o/r --mode default --workspace provider-worktree
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$base/.claude/worktrees/pr" ] && ok "start after a hand-deleted worktree folder works" || bad "stale registration: exit $rc: $out / $err"
rs stop pr
rs clean "$base/.claude/worktrees/pr"

echo "== a folder that is not the base's worktree is refused and left as it is"
mkdir -p "$base/.claude/worktrees/plain"; echo keep > "$base/.claude/worktrees/plain/mark"
rs start plain https://github.com/o/r --mode default --workspace provider-worktree
[ "$rc" = 5 ] && [ "$(cat "$base/.claude/worktrees/plain/mark" 2>/dev/null)" = keep ] && [ ! -e "$st/plain.workspace" ] \
  && ok "a plain folder at the worktree path: exit 5, folder unchanged, no record" || bad "plain folder: exit $rc: $out / $err"
rs clean "$base/.claude/worktrees/plain"
[ "$rc" = 5 ] && [ -d "$base/.claude/worktrees/plain" ] && ok "clean leaves a folder no record or git worktree names" || bad "clean of a plain folder: exit $rc: $out"
rm -rf "$base/.claude/worktrees/plain"

echo "== warnings that do not stop the start"
git -C "$base" remote set-url origin "$t/remotes/o/missing.git"
rs start fw "$base" --mode default --workspace provider-worktree
[ "$rc" = 0 ] && grep -q 'fetch of origin' <<<"$err" && ok "a failed fetch warns on stderr and the start goes on" || bad "failed fetch: exit $rc: $err"
rs stop fw
git -C "$base" remote set-url origin "$t/remotes/o/r.git"
git init -q --bare -b main "$t/remotes/o/n.git"; git clone -q "$t/remotes/o/n.git" "$t/seed2" 2>/dev/null
( cd "$t/seed2" && git checkout -q -b main && echo hi > f && git add f && git commit -qm one && git push -q origin main )
git clone -q "$t/remotes/o/n.git" "$HOME/proj/n"
rs start ni "$HOME/proj/n" --mode default --workspace provider-worktree
[ "$rc" = 0 ] && grep -q 'not ignored' <<<"$err" && ok "a repo that does not ignore .claude/worktrees/ gets a warning and the start goes on" || bad "no ignore: exit $rc: $err"
rs stop ni

echo "== --tmux-name: the folder is still the one workspace printed for <name>; the record and the running check follow the tmux name"
rs start tw https://github.com/o/r --mode default --workspace provider-worktree --tmux-name tt
twt=$base/.claude/worktrees/tw
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$twt" ] && ok "the pane is in .claude/worktrees/<name>, not .claude/worktrees/<tmux name>" || bad "tmux-name start: exit $rc: $out / $err; pane: $(head -1 "$t/args")"
[ ! -e "$base/.claude/worktrees/tt" ] && [ "$(cat "$st/tt.workspace" 2>/dev/null)" = "$twt"$'\t'"$base" ] && ok "the record is the tmux name's" || bad "record: $(cat "$st/tt.workspace" 2>&1); tt folder: $(ls -d "$base/.claude/worktrees/tt" 2>&1)"
rs clean "$twt"
[ "$rc" = 5 ] && grep -q "^kept $twt: session tt is running in it" <<<"$out" && [ -d "$twt" ] && ok "clean refuses while the tmux-named session runs" || bad "clean while tt runs: exit $rc: $out"
rs stop tt
rs clean "$twt"
[ "$rc" = 0 ] && [ ! -e "$twt" ] && ok "after stop, clean removes it" || bad "clean after stop: exit $rc: $out"

echo "== an absolute <main> is its own base, and clean still finds it the second time"
rs start abs "$base" --mode default --workspace provider-worktree
[ "$rc" = 0 ] && [ "$(head -1 "$t/args")" = "$base/.claude/worktrees/abs" ] && ok "an absolute path is the base" || bad "absolute: exit $rc: $out / $err"
rs stop abs
printf '' > "$conf/bases"
rs clean "$base/.claude/worktrees/abs"; r1=$rc
rs clean "$base/.claude/worktrees/abs"
[ "$r1" = 0 ] && [ "$rc" = 0 ] && grep -q 'already gone' <<<"$out" && ok "removed once, then already gone, with no bases file" || bad "absolute clean: $r1 then $rc: $out"

rs_summary
