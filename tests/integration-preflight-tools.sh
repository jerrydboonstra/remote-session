#!/usr/bin/env bash
# integration-preflight-tools.sh: preflight on host local runs where timeout does not exist (a stock Mac), and names a missing
# python3 or coreutils tool in one line instead of failing later, and checks the Claude Code version against the floor; the
# cloud send runs without timeout too. Each case
# runs the script under a PATH made of links to every tool on this machine's PATH except the ones left out, with a bash
# that ignores login profiles (a Mac's login shell has no timeout either, and Debian's /etc/profile would put it back),
# a fake claude and a throwaway HOME. Runs offline, on Linux or a Mac, with no tmux server started.
# Usage: tests/integration-preflight-tools.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir
real_bash=$(command -v bash)
real_claude=$(command -v claude 2>/dev/null) && before=$(cksum < "$real_claude") || before=""
for c in tmux python3; do command -v "$c" >/dev/null 2>&1 || { echo "needs $c on PATH"; exit 2; }; done

# mkbin <name> <tool>...: $t/<name>, links to every tool on the real PATH except the named ones, bash and claude, plus the login-less bash and the fake claude, written as files
mkbin() {
  local b=$t/$1 d f n x; shift; mkdir -p "$b"
  for d in $(tr ':' ' ' <<<"$PATH"); do
    for f in "$d"/*; do
      n=${f##*/}; [ -e "$f" ] || continue
      case $n in bash|claude) continue ;; esac   # both are written below; a link to the real one would be written through
      for x in "$@"; do [ "$n" = "$x" ] && continue 2; done
      [ -e "$b/$n" ] || ln -s "$f" "$b/$n" 2>/dev/null
    done
  done
  rm -f "$b/bash" "$b/claude"   # never write through a link: a link to the real claude would overwrite it
  printf '#!%s\ncase "${1:-}" in -lc) shift; set -- -c "$@" ;; esac\nexec %s --noprofile --norc "$@"\n' "$real_bash" "$real_bash" > "$b/bash"
  rs_fake_claude "$b/claude" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in --version) cat "$HOME/claude-version" 2>/dev/null || echo "9.9.9 (fake)"; [ ! -e "$HOME/claude-version-fails" ]; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) { pwd -P; ls -ld . | cut -c1-10; [ -O . ] && echo own || echo other; printf '%s\n' "$@"; } > "$HOME/p-call"; if [ "${3:-}" = --cloud ]; then echo "Sent to cloud session"; else [ ! -e "$HOME/claude-p-fails" ] || exit 1; echo OK; fi; exit ;; esac
EOS
  chmod +x "$b/bash" "$b/claude"
}
home=$t/home; mkdir -p "$home/runs" "$home/.local/state/remote-session"
printf '{"hasCompletedOnboarding": true, "projects": {"%s/runs": {"hasTrustDialogAccepted": true}}}\n' "$home" > "$home/.claude.json"
# rs <bin> <args>...: the script under that bin as its whole PATH
rs() { local b=$t/$1; shift; out=$(env -i HOME="$home" PATH="$b" REMOTE_SESSION_HOST=local REMOTE_SESSION_RUNS="$home/runs" "$b/bash" "$here/remote-session" "$@" 2>&1); rc=$?; }

echo "== no timeout on the PATH"
mkbin notimeout timeout gtimeout
for c in tmux python3 claude; do [ -x "$t/notimeout/$c" ] || [ -L "$t/notimeout/$c" ] || bad "setup: $c missing from the test's PATH"; done
PATH=$t/notimeout command -v timeout >/dev/null 2>&1 && bad "setup: timeout is still on the test's PATH"
rs notimeout preflight
[ "$rc" = 0 ] && grep -q "ok    model haiku answers" <<<"$out" && ok "preflight passes: the model check runs without timeout" || bad "preflight without timeout: exit $rc: $out"

echo "== a cloud send without timeout"
echo "sess_fake https://claude.ai/code/session_fake $home" > "$home/.local/state/remote-session/probe.cloud"
rs notimeout send probe "hello"
[ "$rc" = 0 ] && grep -q "sent (cloud" <<<"$out" && ok "the cloud send runs without timeout" || bad "cloud send without timeout: exit $rc: $out"

echo "== no python3"
mkbin nopy python3
rs nopy preflight
[ "$rc" = 5 ] && [ "$(grep -c 'python3 missing' <<<"$out")" = 1 ] && grep -q "FAIL  python3 missing" <<<"$out" && ok "a missing python3 fails preflight, named in one line" || bad "preflight without python3: exit $rc: $out"
grep -qE 'unreadable|not done|no folder trust' <<<"$out" && bad "the trust check ran without python3: $out" || ok "no confusing trust failure follows it"

echo "== a coreutils tool missing"
for c in seq tr date paste mktemp; do
  mkbin no-$c "$c"
  rs no-$c preflight
  [ "$rc" = 5 ] && [ "$(grep -c "$c missing" <<<"$out")" = 1 ] && grep -q "FAIL  $c missing (a standard tool remote-session calls)" <<<"$out" && ok "no $c: one FAIL line names it" || bad "preflight without $c: exit $rc: $out"
done
rs notimeout preflight
# the fake claude, login and trust are all in place, so this preflight passes: exit 0 and no "missing" FAIL line
if [ "$rc" = 0 ] && ! grep -q 'FAIL  .* missing' <<<"$out"; then ok "with every tool there, preflight passes and reports no tool missing"; else bad "a PATH with everything: exit $rc: $out"; fi
# the check can fail: a full PATH minus paste must trip the same assertion
mkbin nopaste paste; rs nopaste preflight
[ "$rc" = 5 ] && grep -q 'FAIL  .* missing' <<<"$out" && ok "the assertion above would catch a missing tool" || bad "no-paste preflight not caught: exit $rc: $out"
echo "== the Claude Code version"
# ver <what claude --version prints>: preflight against that claude
ver() { printf '%s\n' "$1" > "$home/claude-version"; rs notimeout preflight; }
ver "2.1.295 (Claude Code)"
[ "$rc" = 5 ] && grep -qE '^  FAIL  claude 2\.1\.295 .*2\.1\.296.*claude update' <<<"$out" && ok "2.1.295 fails preflight: found version, floor and the upgrade command" || bad "2.1.295: exit $rc: $out"
for v in 2.1.296 2.1.1000 2.2.0 3.0.0; do
  ver "$v (Claude Code)"
  [ "$rc" = 0 ] && grep -qxF "  ok    claude $v (Claude Code)" <<<"$out" && ! grep -q FAIL <<<"$out" && ok "$v passes, with its version row" || bad "$v: exit $rc: $out"
done
for v in 2.0.999 1.9.999; do
  ver "$v (Claude Code)"
  [ "$rc" = 5 ] && grep -qF "FAIL  claude $v " <<<"$out" && ok "$v is below the floor" || bad "$v: exit $rc: $out"
done
ver $'warning: a line the login shell printed first\n2.1.295 (Claude Code)'
[ "$rc" = 5 ] && grep -qF "FAIL  claude 2.1.295 " <<<"$out" && ok "a line printed before the version doesn't hide it" || bad "noise first: exit $rc: $out"
ver "Claude Code, some build"
[ "$rc" = 0 ] && grep -q '^  ?     claude: version unknown' <<<"$out" && ! grep -q FAIL <<<"$out" && ok "an unreadable version says version unknown and does not fail preflight" || bad "unreadable: exit $rc: $out"
touch "$home/claude-version-fails"; ver "9.9.9 (Claude Code)"
[ "$rc" = 0 ] && grep -q '^  ?     claude: version unknown' <<<"$out" && ! grep -q 'ok    claude' <<<"$out" && ok "a --version that exits non-zero is unknown, whatever it printed" || bad "failing --version: exit $rc: $out"
rm -f "$home/claude-version" "$home/claude-version-fails"

echo "== claude -p never runs in a folder another account can write to"
# private <what>: the last -p call ran in a mode-700 folder of this account directly under its HOME, not under /tmp (claude
# reads instruction files up the tree, and another account can plant one in /tmp), and the folder is gone now
shared=$(cd /tmp && pwd -P)
private() {
  local d; d=$(sed -n 1p "$home/p-call" 2>/dev/null)
  [ -n "$d" ] && [ "${d%/*}" = "$(cd "$home" && pwd -P)" ] && [ "$(sed -n 2p "$home/p-call")" = drwx------ ] && [ "$(sed -n 3p "$home/p-call")" = own ] && ok "$1: a private folder under HOME" || bad "$1 ran in: $(sed -n 1,3p "$home/p-call" 2>/dev/null | tr '\n' ' ')"
  [ -n "$d" ] && [ "$d" != "$shared" ] && [ ! -e "$d" ] && ok "$1: the folder is removed afterwards" || bad "$1: ${d:-no folder} is still there"
}
rm -f "$home/p-call"; rs notimeout preflight
private preflight
a=" $(sed -n '4,$p' "$home/p-call" | tr '\n' ' ')"
[[ $a == *" --setting-sources user "* && $a == *" --strict-mcp-config "* ]] && ok "preflight loads no project settings or MCP config" || bad "preflight's claude -p arguments:$a"
rm -f "$home/p-call"; touch "$home/claude-p-fails"; rs notimeout preflight; rm -f "$home/claude-p-fails"
[ "$rc" = 5 ] && grep -q 'FAIL  model haiku' <<<"$out" && ok "a model that doesn't answer still fails preflight" || bad "failing model call: exit $rc: $out"
private "a failed preflight"
echo "sess_fake https://claude.ai/code/session_fake $home/gone" > "$home/.local/state/remote-session/probe.cloud"
rm -f "$home/p-call"; rs notimeout send probe "hello"
[ "$rc" = 0 ] && ok "a cloud send whose folder is gone still sends" || bad "cloud send, folder gone: exit $rc: $out"
private "a cloud send whose folder is gone"
echo "sess_fake https://claude.ai/code/session_fake $home/runs" > "$home/.local/state/remote-session/probe.cloud"
rm -f "$home/p-call"; rs notimeout send probe "hello"
[ "$(sed -n 1p "$home/p-call" 2>/dev/null)" = "$(cd "$home/runs" && pwd -P)" ] && [ -d "$home/runs" ] && ok "a cloud send still runs in the recorded folder, and leaves it" || bad "cloud send with its folder: exit $rc: $(sed -n 1p "$home/p-call" 2>/dev/null)"

# a mktemp that fails: neither call falls back to another folder
mkbin nomk mktemp; printf '#!/bin/sh\nexit 1\n' > "$t/nomk/mktemp"; chmod +x "$t/nomk/mktemp"
rm -f "$home/p-call"; rs nomk preflight
[ "$rc" = 5 ] && grep -q 'FAIL  model haiku: no private folder' <<<"$out" && [ ! -e "$home/p-call" ] && ok "no folder, no model call" || bad "preflight with a failing mktemp: exit $rc: $out"
echo "sess_fake https://claude.ai/code/session_fake $home/gone" > "$home/.local/state/remote-session/probe.cloud"
rs nomk send probe "hello"
[ "$rc" != 0 ] && grep -q 'cloud send failed' <<<"$out" && [ ! -e "$home/p-call" ] && ok "no folder, no cloud send" || bad "cloud send with a failing mktemp: exit $rc: $out"

echo "== the real claude, if there is one, is untouched"
[ -z "$before" ] && ok "no claude on this PATH to touch" || { [ "$(cksum < "$real_claude")" = "$before" ] && ok "$real_claude is unchanged" || bad "$real_claude was overwritten"; }
rs_summary
