#!/usr/bin/env bash
# integration-fake-claude.sh: the fake-claude helpers in tests/lib/common.sh make what they say. A fake claude has to run under
# the name claude (or a version, 9.9.9), because tmux names a pane's program from the process, not from a script's name. This
# makes each form and checks the process name and the wrapper. (unit-no-fake-claude-copies.sh checks that no test makes its own.)
# Runs offline. Usage: tests/integration-fake-claude.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")" && pwd)
rs_tmpdir
mkdir -p "$t/bin" "$t/out"

# comm <pid>: the name the process runs under (macOS ps prints the path)
comm() { basename "$(ps -p "$1" -o comm= 2>/dev/null | head -1)"; }

echo "== the helpers exist"
for fn in rs_claude_copy rs_fake_claude; do
  type "$fn" >/dev/null 2>&1 && ok "$fn is defined in lib/common.sh" || bad "$fn is not defined in lib/common.sh"
done
have=0; type rs_claude_copy >/dev/null 2>&1 && type rs_fake_claude >/dev/null 2>&1 && have=1

if [ "$have" = 1 ]; then
echo "== a copy of sleep runs as claude and as a version"
rs_claude_copy sleep "$t/sleeper/claude" "$t/sleeper/9.9.9"
for n in claude 9.9.9; do
  [ -x "$t/sleeper/$n" ] && "$t/sleeper/$n" 0 && ok "sleeper/$n is a program that runs" || bad "sleeper/$n does not run"
  "$t/sleeper/$n" 30 & pid=$!
  for _ in $(seq 1 50); do [ "$(comm "$pid")" = "$n" ] && break; sleep 0.1; done   # poll
  [ "$(comm "$pid")" = "$n" ] && ok "the process is named $n" || bad "the process is named '$(comm "$pid")', not $n"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
done

echo "== a copy of cat runs as claude"
rs_claude_copy cat "$t/cat/claude"
[ "$(echo x | "$t/cat/claude")" = x ] && ok "cat/claude copies its input" || bad "cat/claude does not copy its input"
mkfifo "$t/fifo"
"$t/cat/claude" < "$t/fifo" > /dev/null & pid=$!
exec 3> "$t/fifo"
for _ in $(seq 1 50); do [ "$(comm "$pid")" = claude ] && break; sleep 0.1; done   # poll
[ "$(comm "$pid")" = claude ] && ok "the cat process is named claude" || bad "the cat process is named '$(comm "$pid")'"
exec 3>&-; wait "$pid" 2>/dev/null

echo "== a link to bash runs scripts as claude (ps names it; tmux on a Mac names the real bash)"
rs_claude_copy bash "$t/linked/claude"
[ -L "$t/linked/claude" ] && ok "bash is linked, not copied" || bad "bash was not linked"
got=$("$t/linked/claude" -c 'ps -p $$ -o comm=; :' 2>/dev/null | head -1)
[ "$(basename "${got:-none}")" = claude ] && ok "linked/claude runs a script as claude" || bad "linked/claude runs a script as '${got:-nothing}'"

echo "== a re-signed copy of bash runs scripts as claude, for a test that reads the pane's name from tmux"
if (rs_claude_copy bashcopy "$t/real/claude" "$t/real/9.9.9") >/dev/null 2>&1; then
  for n in claude 9.9.9; do
    [ -f "$t/real/$n" ] && [ ! -L "$t/real/$n" ] && [ -x "$t/real/$n" ] && ok "real/$n is a regular file, not a link" || bad "real/$n is not a regular executable file"
  done
  got=$("$t/real/claude" -c 'ps -p $$ -o comm=; :' 2>/dev/null | head -1)
  [ "$(basename "${got:-none}")" = claude ] && ok "real/claude runs a script as claude (ps comm)" || bad "real/claude runs a script as '${got:-nothing}'"
  # macOS: tmux names a pane from the kernel's process name (pbsi_comm), which ps prints as ucomm. A link keeps bash there; a copy takes the new name.
  if [ "$(uname)" = Darwin ]; then
    for n in claude 9.9.9; do
      got=$("$t/real/$n" -c 'ps -p $$ -o ucomm=; :' 2>/dev/null | head -1)
      [ "${got// /}" = "$n" ] && ok "real/$n's kernel name (ucomm) is $n" || bad "real/$n's kernel name (ucomm) is '${got:-nothing}'"
    done
  fi
else
  bad "rs_claude_copy bashcopy makes no copy of bash"
fi

echo "== integration-reload.sh reads its panes through tmux, so its fake claudes are copies, not links"
if grep -nE 'rs_claude_copy[[:space:]]+bash[[:space:]]' "$here/integration-reload.sh" | grep -v '^[0-9]*:[[:space:]]*#' | grep -q .; then
  bad "integration-reload.sh links bash as claude: $(grep -nE 'rs_claude_copy[[:space:]]+bash[[:space:]]' "$here/integration-reload.sh" | tr '\n' ' ')"
else ok "integration-reload.sh does not link bash as claude"; fi
[ "$(grep -cE '^[[:space:]]*rs_claude_copy[[:space:]]+bashcopy[[:space:]]' "$here/integration-reload.sh")" = 2 ] && ok "integration-reload.sh makes both its fake claudes with the copy form" || bad "integration-reload.sh does not make both fake claudes with rs_claude_copy bashcopy"

echo "== a fake claude written from stdin, and one that runs a script under a copy"
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
echo "fake got: \$*"
EOS
[ -x "$t/bin/claude" ] && [ "$("$t/bin/claude" one two)" = "fake got: one two" ] && ok "stdin becomes an executable fake claude" || bad "fake claude from stdin: $("$t/bin/claude" one two 2>&1)"
printf '%s\n' 'echo "script under $(basename "$(ps -p $$ -o comm=)"): $*"' > "$t/behaviour.sh"
rs_fake_claude "$t/bin/wrapped" "$t/linked/claude" "$t/behaviour.sh"
[ "$("$t/bin/wrapped" a b 2>&1)" = "script under claude: a b" ] && ok "the wrapper runs the script under the linked bash, with its arguments" || bad "wrapper: $("$t/bin/wrapped" a b 2>&1)"
fi

rs_summary
