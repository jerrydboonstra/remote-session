#!/usr/bin/env bash
# integration-send-draft.sh: send refuses, and says so, when the session's prompt box already holds text (the owner's draft), whether the
# session is idle or busy, and leaves the box and the session's input untouched; an empty box still takes a send. A fake
# claude (a copy of cat, named as claude's binary is) draws the box and writes what it is given to a file, in a throwaway
# tmux server in local mode. Runs offline, on Linux or a Mac. Usage: tests/integration-send-draft.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (tmux names the pane's command from the program running): macOS kills a
# copy of its own signed cat, so there it takes Homebrew's gcat; Ubuntu's uutils cat runs only under its own name, so
# there it takes gnucat
rs_claude_copy cat "$t/cat/claude"
# the fake claude: logs the SessionStart event the hooks would, draws a prompt, then copies its input to got.<dir>
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
if [ "\$(basename "\$PWD")" = askborder ]; then cat "$here/../tests/fixtures-dialog/askuserquestion-border.screen"; exec "$t/cat/claude" > "$t/got.askborder"; fi
if [ "\$(basename "\$PWD")" = asktitled ]; then cat "$here/../tests/fixtures-dialog/askuserquestion-titled-border.screen"; exec "$t/cat/claude" > "$t/got.asktitled"; fi
if [ "\$(basename "\$PWD")" = rcmenu ]; then cat "$here/../tests/fixtures-dialog/rc-menu-continue.screen"; exec "$t/cat/claude" > "$t/got.rcmenu"; fi
b=\$(printf '─%.0s' \$(seq 1 40)); case "\$(basename "\$PWD")" in drafted) box="❯ half typed words" ;; utf8) box="❯ café ✓" ;; queued) box="❯ Press up to edit queued messages" ;; stranded|mismatch) box="❯ Reply with the word NOPE." ;; pasted) box="❯ [Pasted text #1 +3 lines]" ;; *) box="❯ " ;; esac
printf '%s\n%s\n%s\n  ⏸ manual mode on\n' "\$b" "\$box" "\$b"
exec "$t/cat/claude" > "$t/got.\$(basename "\$PWD")"
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# busy <name>: the hook log says a tool is running, so a send queues at once instead of waiting for a prompt event
busy() { echo "$(date +%s) PreToolUse" >> "$HOME/.local/state/remote-session/$1.events"; }

prompts() { grep -c ' UserPromptSubmit$' "$HOME/.local/state/remote-session/$1.events" 2>/dev/null || true; }

echo "== a draft in the box"
rs start drafted drafted --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
rs send drafted "Reply with the word NOPE."
[ "$rc" = 5 ] && grep -q 'has a draft in its prompt box (16 bytes)' <<<"$out" && ! grep -q 'half typed' <<<"$out" && ok "an idle send is refused (exit 5), says a draft is in the box and does not repeat it" || bad "idle send: exit $rc: $out"
sleep 1   # hold: a refused send must reach nothing; there is no state to poll for
[ ! -s "$t/got.drafted" ] && ok "nothing reached the session" || bad "the session read: $(cat "$t/got.drafted")"
rs idle drafted
[ "$rc" = 6 ] && [ "$out" = typed ] && ok "idle says typed (exit 6) for a draft in an idle session" || bad "idle: exit $rc: $out"
busy drafted
rs send drafted "Reply with the word NOPE."
[ "$rc" = 5 ] && grep -q 'has a draft' <<<"$out" && ok "a send to a busy session is refused too" || bad "busy send: exit $rc: $out"
sleep 1   # hold: a refused send must reach nothing; there is no state to poll for
[ ! -s "$t/got.drafted" ] && [ "$(prompts drafted)" = 0 ] && ok "still nothing sent, no prompt event" || bad "the session read: $(cat "$t/got.drafted"); prompt events: $(prompts drafted)"
rs stop drafted >/dev/null
# the count is bytes and says so: "café ✓" is 6 characters and 9 bytes, which wc -c reports and wc -m would not
rs start utf8 utf8 --mode default --no-remote-control
rs send utf8 "Reply with the word NOPE."
[ "$rc" = 5 ] && grep -q 'has a draft in its prompt box (9 bytes)' <<<"$out" && ! grep -q 'café' <<<"$out" && ok "a non-ASCII draft is counted in bytes (9 for six characters) and not repeated" || bad "utf8 send: exit $rc: $out"
rs idle utf8
[ "$rc" = 6 ] && [ "$out" = typed ] && ok "idle says typed for a non-ASCII draft" || bad "utf8 idle: exit $rc: $out"
rs stop utf8 >/dev/null

echo "== text an earlier send left in the box (its Enter was lost) is not a draft: idle says idle, and the next send clears it"
pend=$HOME/.local/state/remote-session
rs start stranded stranded --mode default --no-remote-control
printf %s "Reply with the word NOPE." > "$pend/stranded.pending"
rs idle stranded
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "the box holds the text the pending record names: idle, exit 0" || bad "stranded idle: exit $rc: $out"
rs stop stranded >/dev/null
rs start pasted pasted --mode default --no-remote-control
printf %s "a long message that Claude folded into a placeholder" > "$pend/pasted.pending"
rs idle pasted
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "a [Pasted text placeholder with a pending record: idle, exit 0" || bad "pasted idle: exit $rc: $out"
rs stop pasted >/dev/null
rs start mismatch mismatch --mode default --no-remote-control
printf %s "some other message" > "$pend/mismatch.pending"
rs idle mismatch
[ "$rc" = 6 ] && [ "$out" = typed ] && ok "box text the pending record doesn't name is a draft: typed, exit 6" || bad "mismatch idle: exit $rc: $out"
rs stop mismatch >/dev/null

echo "== Claude's own hint while a message is queued is not a draft"
rs start queued queued --mode default --no-remote-control
busy queued
rs send queued "Reply with the word ONE."
[ "$rc" = 0 ] && grep -q queued <<<"$out" && ok "a second queued message is taken, though the box shows the hint" || bad "send: exit $rc: $out"
rs idle queued
[ "$rc" = 1 ] && [ "$out" = busy ] && ok "idle says busy, not typed, while Claude's hint fills the box" || bad "queued idle: exit $rc: $out"
rs stop queued >/dev/null

echo "== an empty box takes a send"
rs start clean clean --mode default --no-remote-control
busy clean
rs send clean "Reply with the word YES."
[ "$rc" = 0 ] && grep -q queued <<<"$out" && ok "a send into an empty box goes through" || bad "send: exit $rc: $out"
rs idle clean
[ "$rc" = 1 ] && [ "$out" = busy ] && ok "an empty box in a busy session says busy" || bad "clean idle: exit $rc: $out"
rs stop clean >/dev/null
echo "== an empty box in an idle session says idle"
rs start empty clean --mode default --no-remote-control
rs idle empty
[ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle says idle (exit 0) with nothing in the box" || bad "empty idle: exit $rc: $out"
rs stop empty >/dev/null

echo "== a dialog with a border line under its hint is a dialog, not a draft: the lines between the last two borders are the dialog's own"
rs start askborder askborder --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start askborder: exit $rc: $out"
rs idle askborder
[ "$rc" = 9 ] && [ "$out" = dialog ] && ok "idle says dialog (exit 9)" || bad "askborder idle: exit $rc: $out"
rs send askborder "Reply with the word NOPE."
[ "$rc" = 9 ] && grep -q 'has a dialog open' <<<"$out" && ok "send is refused as a dialog (exit 9), not as a draft" || bad "askborder send: exit $rc: $out"
busy askborder   # the live case: the dialog opens mid-turn, so the last event is a tool's
rs send askborder "Reply with the word NOPE."
[ "$rc" = 9 ] && grep -q 'has a dialog open' <<<"$out" && ok "a send mid-turn is refused as a dialog too" || bad "busy askborder send: exit $rc: $out"
sleep 1   # hold: a refused send must reach nothing; there is no state to poll for
[ ! -s "$t/got.askborder" ] && ok "nothing reached the session" || bad "the session read: $(cat "$t/got.askborder")"
rs stop askborder >/dev/null

echo "== a dialog whose border under the hint carries the session's title is a dialog, not a draft"
rs start asktitled asktitled --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start asktitled: exit $rc: $out"
rs idle asktitled
[ "$rc" = 9 ] && [ "$out" = dialog ] && ok "idle says dialog (exit 9)" || bad "asktitled idle: exit $rc: $out"
rs send asktitled "Reply with the word NOPE."
[ "$rc" = 9 ] && grep -q 'has a dialog open' <<<"$out" && ok "send is refused as a dialog (exit 9), not as a draft" || bad "asktitled send: exit $rc: $out"
busy asktitled
rs send asktitled "Reply with the word NOPE."
[ "$rc" = 9 ] && grep -q 'has a dialog open' <<<"$out" && ok "a send mid-turn is refused as a dialog too" || bad "busy asktitled send: exit $rc: $out"
sleep 1   # hold: a refused send must reach nothing; there is no state to poll for
[ ! -s "$t/got.asktitled" ] && ok "nothing reached the session" || bad "the session read: $(cat "$t/got.asktitled")"
rs stop asktitled >/dev/null

echo "== the Remote Control menu (its hint is Esc to continue) is a dialog: idle says so, send refuses, stop closes it first"
rs start rcmenu rcmenu --mode default --no-remote-control
[ "$rc" = 0 ] && ok "start" || bad "start rcmenu: exit $rc: $out"
rs idle rcmenu
[ "$rc" = 9 ] && [ "$out" = dialog ] && ok "idle says dialog (exit 9) for the menu" || bad "rcmenu idle: exit $rc: $out"
rs send rcmenu "Reply with the word NOPE."
[ "$rc" = 9 ] && grep -q 'has a dialog open' <<<"$out" && ok "send is refused with exit 9" || bad "rcmenu send: exit $rc: $out"
sleep 1   # hold: a refused send must reach nothing; there is no state to poll for
[ ! -s "$t/got.rcmenu" ] && ok "nothing reached the session" || bad "the session read: $(cat "$t/got.rcmenu")"
rs stop rcmenu >/dev/null
grep -q $'\033/exit' "$t/got.rcmenu" && ok "stop pressed Escape before /exit" || bad "stop sent no Escape before /exit: $(od -c "$t/got.rcmenu" | head -3)"

echo '== Claude still accepts a slash send'
rs start slash slash --mode default --no-remote-control
[ "$rc" = 0 ] && ok 'slash session starts' || bad "slash start: $rc/$out"
rs send slash /help
[ "$rc" = 0 ] && [ "$(grep -o /help "$t/got.slash" | wc -l | tr -d ' ')" = 1 ] && ok 'Claude slash send arrives once' || bad "slash send: $rc/$out"
rs stop slash >/dev/null

rs_summary
