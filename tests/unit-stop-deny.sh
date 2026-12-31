#!/usr/bin/env bash
# Offline check of end_claude (stop's way out) and deny_prompt against a scripted claude, as Claude Code 2.1.296
# behaves: a message queued during a turn runs as a new turn right after the interrupt, /exit with an interrupted
# shell still running asks "Background work is running" first, and a denied turn may go on. Runs the real functions
# with tmux, the screen and sleep faked here, so no tmux server or Claude session is used and no time passes.
# Usage: tests/unit-stop-deny.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RS=$ROOT/bin/remote-session
. "$ROOT/tests/lib/host-body.sh"
htext=$(rs_host_text "$ROOT")
# each function whole: a one-line one, or from its opening line to the closing } at the start of a line
fns=$(for f in last_event last_time at_prompt pane_footer dialog_open rc_menu_open nodim input_text turn_ended ended_twice limit_shown limit_wait idle_or_dialog screen_state claude_name claude_walk claude_alive claude_suspended status_state state_why events_state state \
    end_claude deny_prompt exit_claude put; do
  awk -v f="$f" 'index($0, f "() {") == 1 { on = 1; print; if ($0 ~ /}[[:space:]]*$/ && $0 !~ /{[[:space:]]*$/) on = 0; next }
    on { print; if ($0 ~ /^}/) on = 0 }' <<<"$htext"; done)
[ "$(grep -c '^[a-z_]*() {' <<<"$fns")" = 26 ] || { echo "couldn't read the functions from $ROOT/lib"; exit 2; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT

# run <script of shell lines>: the functions, the fake, then the lines, in a fresh bash; prints what they print
run() {
  { cat <<EOF
set -uo pipefail
S=rs-x EV=$t/x.events F=$t/fake
$fns
say() { echo "\$*"; }
# the typing lock itself is tests/integration-reload.sh's; here it is always free
TLOCK=""
type_lock() { TLOCK=held; }
type_unlock() { TLOCK=""; }
fail() { echo "fail: \$*"; exit 5; }
# the fake's state (keep and get; put is the script's own, which hands tmux text on stdin), in files, since state() runs in a subshell: mode (busy|idle|permission|working|dialog|exited),
# input (the prompt box), and the scenario's flags (drain: a queued message waits; bg: a shell runs in the background)
get() { cat "\$F.\$1" 2>/dev/null; }
keep() { printf '%s' "\$2" > "\$F.\$1"; }
B=\$(printf '─%.0s' \$(seq 1 40))
pane() {
  case \$(get mode) in
    busy|working) printf '❯ do it\n⏺ Bash(sleep 60)\n  ⎿  Running…\n\n%s\n❯ %s\n%s\n  esc to interrupt\n' "\$B" "\$(get input)" "\$B" ;;
    idle) printf '❯ do it\n  ⎿  Interrupted · What should Claude do instead?\n\n%s\n❯ %s\n%s\n  ⏵⏵ bypass permissions on\n' "\$B" "\$(get input)" "\$B" ;;
    permission) printf '❯ do it\n%s\n Bash command\n   rm x\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n Esc to cancel\n' "\$B" ;;
    dialog) printf '%s\n Background work is running\n 1 shell is still running.\n ❯ 1. Exit and stop tasks\n   2. Cancel\n Enter to confirm\n' "\$B" ;;
    exited) printf '\$ \n' ;;
  esac
}
# a queued message drains into a new turn a moment after the interrupt: on the next wait, not at once
sleep() { if [ "\$(get pending)" = 1 ]; then keep pending 0; keep mode busy; echo "\$(date +%s) UserPromptSubmit" >> "\$EV"; fi; }
tm() {
  case \$1 in
    has-session) [ "\$(get mode)" != gone ] ;;
    display) [ "\$(get mode)" = exited ] && echo bash || echo claude ;;
    set-buffer) keep buf "\${@: -1}" ;;
    load-buffer) keep buf "\$(cat)" ;;  # put (the script's own) hands tmux the text on stdin
    paste-buffer) keep input "\$(get input)\$(get buf)" ;;
    capture-pane) pane ;;
    send-keys)
      k=\${@: -1}; echo "\$k" >> "\$F.keys"
      case \$(get mode):\$k in
        busy:C-c|working:C-c) keep mode idle; [ "\$(get drain)" = 1 ] && { keep drain 0; keep pending 1; } ;;
        permission:Escape) keep mode working ;;
        idle:Enter) if [ "\$(get input)" = /exit ]; then keep input ""; [ "\$(get bg)" = 1 ] && keep mode dialog || keep mode exited; fi ;;
        busy:Enter) ;;   # a message sent mid-turn waits, as a queued one does
        dialog:Enter) keep mode exited ;;
        *:C-c) keep input "" ;;
      esac ;;
  esac
}
EOF
  cat; } | bash -s
}
# scenario <mode> <drain> <bg> <last event>: a fresh fake
scenario() { rm -f "$t"/fake.*; printf '%s' "$1" > "$t/fake.mode"; printf '%s' "$2" > "$t/fake.drain"; printf '%s' "$3" > "$t/fake.bg"
  echo "$(( $(date +%s) - 1 )) $4" > "$t/x.events"; }
ends() { local out; out=$(run <<<'end_claude && echo EXITED || echo STUCK'); [ "${out##*$'\n'}" = EXITED ]; }
keys() { tr '\n' ' ' < "$t/fake.keys" 2>/dev/null; }

echo "== stop: end_claude"
scenario busy 0 0 PreToolUse
ends && ok "from busy: one Ctrl-C, /exit, gone ($(keys))" || bad "from busy: stuck ($(keys))"
scenario busy 1 0 PreToolUse
ends && [ "$(grep -c C-c "$t/fake.keys")" -ge 2 ] && ok "a queued message runs as a new turn: interrupted again ($(keys))" \
  || bad "the drained turn: stuck or one interrupt ($(keys))"
scenario busy 0 1 PreToolUse
ends && [ "$(tail -1 "$t/fake.keys")" = Enter ] && ok "/exit asks about background work: Enter on 1. Exit and stop tasks ($(keys))" \
  || bad "the background-work dialog: stuck ($(keys))"
scenario busy 1 1 PreToolUse
ends && ok "both at once ($(keys))" || bad "both at once: stuck ($(keys))"
scenario permission 0 0 Permission
ends && [ "$(head -1 "$t/fake.keys")" = Escape ] && ok "from a permission prompt: Escape first ($(keys))" || bad "from a permission prompt: stuck ($(keys))"
scenario idle 0 0 Stop
ends && ! grep -q C-c "$t/fake.keys" && ok "from idle: no interrupt, /exit only ($(keys))" || bad "from idle: $(keys)"
scenario idle 0 0 Stop
out=$(run <<'EOF'
keep input "Afterwards reply with the word QUEUED-OK."
keep mode idle
end_claude && echo EXITED || echo STUCK
EOF
)
[ "${out##*$'\n'}" = EXITED ] && ok "a message left in the box is cleared before /exit ($(keys))" || bad "a message in the box: $out ($(keys))"
scenario busy 0 0 PreToolUse
# a tmux that records keys and never lets claude exit; kept in a variable, since Apple's bash 3.2 can't parse a
# case's ;; inside $(... <<'EOF'). It reads load-buffer's stdin as tmux does: a fake that exits first can break put's pipe
deaf_tm='tm() { case $1 in send-keys) echo "${@: -1}" >> "$F.keys" ;; load-buffer) cat > /dev/null ;; display) echo claude ;; has-session) return 0 ;; esac; }'
out=$(run <<<"$deaf_tm
end_claude && echo EXITED || echo STUCK")
[ "${out##*$'\n'}" = STUCK ] && [ "$(grep -c C-c "$t/fake.keys")" = 3 ] && ok "a claude that ignores everything: three interrupts, then it gives up (stop kills)" \
  || bad "an unresponsive claude: $out ($(keys))"

# more text than a pipe holds, so a fake that exits without reading it breaks put's pipe every time, not only under load
out=$(run <<<"$deaf_tm
type_lock send; put \"\$(printf '%200000s' x)\" && echo TOOK" 2>&1)
[ "${out##*$'\n'}" = TOOK ] && ok "the unresponsive claude's fake tmux reads the text put pipes to it" \
  || bad "an unresponsive claude's fake: put's pipe broke: $out"

echo "== deny: deny_prompt"
scenario permission 0 0 Permission
out=$(run <<<'deny_prompt; echo "rc $?"')
grep -q '^denied; the session may keep working, so wait for idle before you send$' <<<"$out" && [ "$(tail -1 "$t/x.events" | cut -d' ' -f2)" = Denied ] \
  && ok "the dialog closes: denied, Denied logged, no wait for the turn" || bad "deny: $out; last event $(tail -1 "$t/x.events")"
out=$(run <<<'state')
[ "$out" = busy ] && ok "a denied turn that goes on reads busy" || bad "after deny, going on: $out"
echo "$(date +%s) Stop" >> "$t/x.events"
out=$(run <<<'state')
[ "$out" = idle ] && ok "and idle once it stops" || bad "after deny, then Stop: $out"
# a denied turn whose screen shows it over: busy for the first seconds, which is when 2.1.296 may still go on, then idle
scenario idle 0 0 Permission; echo "$(date +%s) Denied" >> "$t/x.events"
out=$(run <<<'state')
[ "$out" = busy ] && ok "just denied, the screen ended: busy for a few seconds" || bad "just denied: $out"
scenario idle 0 0 Permission; echo "$(( $(date +%s) - 60 )) Denied" >> "$t/x.events"
out=$(run <<<'state')
[ "$out" = idle ] && ok "denied a minute ago, the screen ended: idle" || bad "denied a minute ago: $out"
scenario permission 0 0 Permission
out=$(run <<<"$deaf_tm
deny_prompt; echo \"rc \$?\"")
grep -q 'dialog is still up' <<<"$out" && grep -q 'rc 5\|^fail' <<<"$out" && ok "a dialog that stays up: refused, 5" || bad "a stuck dialog: $out"

echo "== claude_walk"
out=$(run <<'EOT'
tm() { echo 10; }
ps() { if [ "$1" = -A ]; then printf '30 20 T claude\n20 10 S wrapper\n'; else echo bash; fi; }
claude_walk =rs-x
EOT
)
if [ "$out" = cT ]; then ok "a claude listed before its parent is found"; else bad "a child listed before its parent: $out"; fi

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
