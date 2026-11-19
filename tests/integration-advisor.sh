#!/usr/bin/env bash
# integration-advisor.sh: `remote-session start --advisor M` passes --advisor M to claude, as --model is passed; with none, none;
# a pairing claude refuses fails the start in claude's words, and a claude too old for it fails at once. (The refusals
# made before any host, and `capabilities`, are in unit-local-args.sh.) A fake claude records its arguments
# in a throwaway tmux server (TMUX_TMPDIR, its own HOME) and a fake ssh runs the host-side script here.
# Runs offline. Usage: tests/integration-advisor.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin" "$t/login-bin"
# the fake claude is on a login shell's PATH only, as Setup promises, so a call that skips the login shell finds none
echo "export PATH=$t/login-bin:$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

rs_fake_ssh
# a fake claude: answers --version, auth status and -p (preflight), and as a session records its arguments, logs the
# SessionStart event the hooks would and draws a prompt and a mode line
rs_fake_claude "$t/login-bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  auth) echo '{"loggedIn": true, "authMethod": "fake"}' ;;
  -p) printf '%s\n' "\$@" > "$t/print-args"; echo OK ;;
  *) printf '%s\n' "\$@" > "$t/args"
     # as claude does for a pairing it refuses
     [[ " \$* " == *" --advisor haiku "* ]] && { printf '\n  Error: The model "haiku" cannot be used as an advisor.\n'; exec sleep 600; }
     # as a claude older than 2.1.174 does: it has no --advisor, so it exits and leaves the shell
     [[ " \$* " == *" --advisor old "* ]] && { echo "error: unknown option '--advisor'" >&2; exit 1; }
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
chmod +x "$t/bin/ssh" "$t/login-bin/claude"
rs() { "$here/remote-session" "$@" 2>&1; }
args() { tr '\n' ' ' < "$t/args"; }


echo "== start --advisor passes it to claude"
out=$(rs start adv run --mode default --no-remote-control --model sonnet --advisor opus); rc=$?
[ "$rc" = 0 ] && grep -q '(sonnet, advisor opus, .*manual mode on)' <<<"$out" && ok "it starts, and names the advisor" || bad "start: exit $rc: $out"
grep -A1 -x -- '--advisor' "$t/args" | tail -1 | grep -qx opus && grep -A1 -x -- '--model' "$t/args" | tail -1 | grep -qx sonnet \
  && ok "claude was given --advisor opus beside --model sonnet" || bad "args: $(args)"
rs stop adv >/dev/null; rm -f "$t/args"

echo "== start without --advisor passes none"
out=$(rs start noadv run --mode default --no-remote-control); rc=$?
[ "$rc" = 0 ] && ! grep -q -- '--advisor' "$t/args" && ! grep -q advisor <<<"$out" && ok "no --advisor reaches claude" || bad "start: exit $rc: $out; args: $(args)"
rs stop noadv >/dev/null; rm -f "$t/args"

echo "== refusals"
out=$(rs start refused run --mode default --no-remote-control --advisor haiku); rc=$?
[ "$rc" = 5 ] && grep -q 'claude refused --advisor haiku: Error: The model "haiku" cannot be used as an advisor' <<<"$out" \
  && ! tmux has-session -t rs-refused 2>/dev/null && ok "a pairing claude refuses fails the start (5), in claude's words, and stops it" \
  || { bad "claude's refusal: exit $rc: $out"; rs stop refused >/dev/null; }
out=$(rs start oldclaude run --mode default --no-remote-control --advisor old); rc=$?
[ "$rc" = 5 ] && grep -q -- "--advisor needs Claude Code 2.1.174 or later, and this host's claude (9.9.9 (fake)) doesn't take it" <<<"$out" \
  && ! tmux has-session -t rs-oldclaude 2>/dev/null && ok "a claude without --advisor fails the start at once (5), naming the version it needs" \
  || { bad "old claude: exit $rc: $out"; rs stop oldclaude >/dev/null; }

rs_summary
