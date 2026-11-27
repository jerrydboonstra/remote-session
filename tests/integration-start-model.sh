#!/usr/bin/env bash
# integration-start-model.sh: with no --model and no REMOTE_SESSION_MODEL, `remote-session start` passes
# no --model to claude, so a session runs on the default a session started by hand on that host gets; preflight
# instead asks Haiku unless a model is named. A fake claude records its arguments in a throwaway tmux server (TMUX_TMPDIR, its own HOME) and
# a fake ssh runs the host-side script here, so no real host, session or network is touched.
# Runs offline. Usage: tests/integration-start-model.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
# exit 2 is a skip: without tmux nothing below can run
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in (apt install tmux, or brew install tmux)"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
# the session's login shell (bash -l) must still find the fake claude
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

rs_fake_ssh
# a fake claude: answers --version, auth status and -p (preflight), and as a session records its arguments, logs the
# SessionStart event the hooks would and draws a prompt and a mode line
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  auth) echo '{"loggedIn": true, "authMethod": "fake"}' ;;
  -p) printf '%s\n' "\$@" > "$t/print-args"; echo OK ;;
  *) printf '%s\n' "\$@" > "$t/args"
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
chmod +x "$t/bin/ssh" "$t/bin/claude"
rs() { "$here/remote-session" "$@" 2>&1; }
args() { tr '\n' ' ' < "$t/args"; }

echo "== start with no model: no --model reaches claude"
out=$(rs start nomodel run --mode default --no-remote-control); rc=$?
[ "$rc" = 0 ] && grep -q 'started nomodel in .*(default model, .*manual mode on)' <<<"$out" && ok "it starts, and says it is the default model" || bad "start: exit $rc: $out"
[ -f "$t/args" ] && ! grep -q -- '--model' "$t/args" && grep -qx -- '--permission-mode' "$t/args" && ok "claude was given no --model" || bad "args: $(args)"
rs stop nomodel >/dev/null; rm -f "$t/args"

echo "== start with REMOTE_SESSION_MODEL: that model"
out=$(REMOTE_SESSION_MODEL=opus rs start envmodel run --mode default --no-remote-control); rc=$?
[ "$rc" = 0 ] && grep -q '(opus, .*manual mode on)' <<<"$out" && grep -q -- '^--model$' "$t/args" && grep -qx opus "$t/args" && ok "the environment's model is passed" || bad "start: exit $rc: $out; args: $(args)"
rs stop envmodel >/dev/null; rm -f "$t/args"

echo "== start --model beats the environment"
out=$(REMOTE_SESSION_MODEL=opus rs start flagmodel run --mode default --no-remote-control --model sonnet); rc=$?
[ "$rc" = 0 ] && grep -qx sonnet "$t/args" && ! grep -qx opus "$t/args" && ok "--model sonnet wins" || bad "start: exit $rc: $out; args: $(args)"
rs stop flagmodel >/dev/null; rm -f "$t/args"

echo "== preflight with no model named asks Haiku, not the host's default model"
rm -f "$t/print-args"; out=$(rs preflight); rc=$?
[ "$rc" = 0 ] && grep -q 'ok    model haiku answers' <<<"$out" && grep -qx -- '--model' "$t/print-args" && grep -qx haiku "$t/print-args" && ok "no model named: preflight passes --model haiku" || bad "preflight: exit $rc: $out; args: $(tr '\n' ' ' < "$t/print-args")"
echo "== a named model still wins in preflight"
rm -f "$t/print-args"; out=$(rs preflight --model sonnet); rc=$?
[ "$rc" = 0 ] && grep -q 'model sonnet answers' <<<"$out" && grep -qx sonnet "$t/print-args" && ! grep -qx haiku "$t/print-args" && ok "--model sonnet is asked as named" || bad "preflight --model: exit $rc: $out; args: $(tr '\n' ' ' < "$t/print-args")"
rm -f "$t/print-args"; out=$(REMOTE_SESSION_MODEL=sonnet rs preflight); rc=$?
[ "$rc" = 0 ] && grep -q 'model sonnet answers' <<<"$out" && grep -qx sonnet "$t/print-args" && ! grep -qx haiku "$t/print-args" && ok "REMOTE_SESSION_MODEL=sonnet is asked as named" || bad "preflight with the environment's model: exit $rc: $out; args: $(tr '\n' ' ' < "$t/print-args")"

rs_summary
