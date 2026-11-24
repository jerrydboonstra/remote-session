#!/usr/bin/env bash
# Offline check of input_text, the screen read stop uses to clear the prompt box before /exit (a message queued behind
# an interrupted turn goes back into the box, and /exit pasted after it would be sent as part of a prompt).
# Runs the real function here, in a fresh bash, with no tmux and no Claude session. Usage: tests/unit-input-text.sh
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RS=$ROOT/bin/remote-session
. "$ROOT/tests/lib/host-body.sh"
fn=$(sed -n '/^nodim() {/,/^}/p;/^input_text() {/,/^}/p' <<<"$(rs_host_text "$ROOT")")
run() { bash -s; }
run <<EOF
pass=0 fail=0
# nodim reads the pane through tm capture-pane, so tm hands back the screen under test
tm() { printf '%s\n' "\$SCREEN"; }
$fn
B=\$(printf '─%.0s' \$(seq 1 40))
# check <what> <box contents> <want: empty or text>
check() {
  SCREEN=\$(printf '❯ hi\n  ⎿  Interrupted · What should Claude do instead?\n\n%s\n%s\n%s\n  ⏸ manual mode on' "\$B" "\$2" "\$B")
  got=\$(input_text)
  if { [ "\$3" = empty ] && [ -z "\$got" ]; } || { [ "\$3" = text ] && [ -n "\$got" ]; } || [ "is:\$got" = "\$3" ]; then pass=\$((pass + 1)); echo "  ok    \$1"
  else fail=\$((fail + 1)); echo "  FAIL  \$1: got '\$got', want \$3"; fi
}
check "an empty box"                    '❯ '                                              empty
check "an empty box, old prompt mark"   '> '                                              empty
check "an empty box padded with a no-break space" "\$(printf '❯\\302\\240')"                     empty
check "a queued message put back"       '❯ Afterwards reply with the word QUEUED-OK.'      text
check "a dim suggested prompt"          "\$(printf '❯ \\033[2mrun the tests\\033[0m')"                    empty
check "a dim placeholder"               "\$(printf '\\033[39m❯ \\033[2mTry \"fix typecheck errors\"\\033[0m')" empty
check "a dim suggestion over two lines, reset on the second" "\$(printf '❯ \\033[2mrun the\n  more tests\\033[0m')" empty
check "a dim suggestion coloured with 256-colour codes" "\$(printf '❯ \\033[2m\\033[38;5;2mrun the tests\\033[0m')" empty
check "a truecolour code in typed words does not turn dim on" "\$(printf '❯ \\033[38;2;215;2;87mhalf typed\\033[0m')" "is:half typed"
check "a colon-form underline code is not left as text" "\$(printf '❯ \\033[4:3m\\033[2mrun the tests\\033[0m')" empty
check "a 256-colour code in typed words does not turn dim on" "\$(printf '❯ \\033[38;5;2mhalf typed\\033[0m')" "is:half typed"
check "typed words beside a dim suggestion" "\$(printf '❯ half typed \\033[2mrun the tests\\033[0m')" "is:half typed "
check "a message over two lines"        "\$(printf '❯ first line\n  second line')"        text
SCREEN=\$(printf '❯ hi\n  some output'); got=\$(input_text)
[ -z "\$got" ] && { pass=\$((pass + 1)); echo "  ok    no box on screen reads empty"; } || { fail=\$((fail + 1)); echo "  FAIL  no box: got '\$got'"; }
echo "== \$pass passed, \$fail failed"
[ "\$fail" = 0 ]
EOF
