#!/usr/bin/env bash
# integration-dim-suggestion.sh: Claude Code's dim suggested prompt (and its dim placeholder) in the prompt box is never shown by
# `screen` as typed text, and `idle` reads the session idle; typed text in the box, and dim text outside it, still show.
# `screen --ghost` prints that cut dim text as a last `ghost: <text>` line (none when the box holds none, or only a no-break-space pad).
# A fake claude (a copy of cat, named as claude's binary is) draws a box with the dim escape codes Claude uses
# (ESC[2m ... ESC[0m), in a throwaway tmux server in local mode. Runs offline, on Linux or a Mac.
# Usage: tests/integration-dim-suggestion.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=local
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub

# a copy of cat that runs under claude's name (tmux names the pane's command from the program running); see rs_claude_copy
rs_claude_copy cat "$t/cat/claude"
# the fake claude: logs the SessionStart event the hooks would, then draws a box by the directory it runs in
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version) echo "9.9.9 (fake)"; exit ;; auth) echo '{"loggedIn": true, "authMethod": "fake"}'; exit ;; -p) echo OK; exit ;; esac
echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
b=\$(printf '─%.0s' \$(seq 1 40)); esc=\$(printf '\033')
case "\$(basename "\$PWD")" in
  suggest) box="❯ \${esc}[2mrun the tests\${esc}[0m" ;;
  placeholder) box="\${esc}[39m❯ \${esc}[2mTry \"fix typecheck errors\"\${esc}[0m" ;;
  nbsp) box="❯ \${esc}[2m \${esc}[0m" ;;
  typed) box="❯ half typed words" ;;
  link) box="❯ \${esc}]8;;http://box.example\${esc}\\\\typed link\${esc}]8;;\${esc}\\\\" ;;
  *) box="❯ " ;;
esac
[ "\$(basename "\$PWD")" = link ] && printf '%s\n' "see \${esc}]8;;http://out.example\${esc}\\\\docs\${esc}]8;;\${esc}\\\\"
printf '%s\n' "\${esc}[2mdim note above the box\${esc}[0m" "\$b" "\$box" "\$b" '  ⏸ manual mode on'
exec "$t/cat/claude" > /dev/null
EOS
chmod +x "$t/bin/claude"
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }

for d in suggest placeholder; do
  echo "== a dim $d in the box"
  rs start $d $d --mode default --no-remote-control
  [ "$rc" = 0 ] && ok "start" || bad "start: exit $rc: $out"
  rs screen $d
  grep -q '^❯ *$' <<<"$out" && ! grep -qE 'run the tests|fix typecheck' <<<"$out" && ok "screen shows an empty box" || bad "screen: $out"
  grep -q 'dim note above the box' <<<"$out" && ! grep -q $'\033' <<<"$out" && ok "screen keeps dim text outside the box, without escape codes" || bad "screen outside the box: $out"
  rs idle $d
  [ "$rc" = 0 ] && [ "$out" = idle ] && ok "idle reads idle" || bad "idle: exit $rc: $out"
  rs stop $d >/dev/null
done

echo "== typed text in the box still shows"
rs start typed typed --mode default --no-remote-control
rs screen typed
grep -q '^❯ half typed words' <<<"$out" && ok "screen shows the typed words" || bad "screen: $out"
rs stop typed >/dev/null

echo "== hyperlinks (OSC 8) print as their text"
rs start link link --mode default --no-remote-control
rs screen link
grep -q '^❯ typed link$' <<<"$out" && grep -q '^see docs$' <<<"$out" && ! grep -q $'\\033' <<<"$out" && ! grep -q 'example' <<<"$out" && ok "a link inside the box and one outside show only their text" || bad "screen: $(LC_ALL=C cat -v <<<"$out" | tail -8)"
rs stop link >/dev/null

echo "== screen --ghost prints the dim text it would cut, as a last line"
for d in suggest placeholder typed link plain nbsp; do
  rs start $d $d --mode default --no-remote-control; [ "$rc" = 0 ] || bad "start $d: exit $rc: $out"
  rs screen $d; plain=$out
  rs screen $d --ghost; g=$out; grc=$rc
  rs screen $d --lines 5 --ghost; g1=$out; rs screen $d --ghost --lines 5; g2=$out; rs screen $d --lines 5; l5=$out
  case $d in
    suggest) want='ghost: run the tests' ;;
    placeholder) want='ghost: Try "fix typecheck errors"' ;;
    *) want='' ;;
  esac
  if [ -n "$want" ]; then
    [ "$grc" = 0 ] && [ "$(tail -1 <<<"$g")" = "$want" ] && [ "$(sed '$d' <<<"$g")" = "$plain" ] && ok "$d: --ghost is the plain screen, then '$want'" || bad "$d --ghost (exit $grc): $g"
    prev=$(printf '%s\n' "$g" | tail -2 | head -1)   # $(...) above hides blank rows before the ghost line; the pane has blank rows under the box, so they must be trimmed first
    [ -n "${prev//[[:space:]]/}" ] && ok "$d: the line just before the ghost line is not blank" || bad "$d: a blank row sits before the ghost line: '$prev'"
    [ "$g1" = "$g2" ] && [ "$(tail -1 <<<"$g1")" = "$want" ] && [ "$(sed '$d' <<<"$g1")" = "$l5" ] && ok "$d: --lines N and --ghost in either order" || bad "$d --lines/--ghost: $g1 | $g2"
  else
    [ "$grc" = 0 ] && [ "$g" = "$plain" ] && ! grep -q '^ghost:' <<<"$g" && ok "$d: --ghost prints what screen prints, no ghost line" || bad "$d --ghost (exit $grc): $g"
  fi
  rs stop $d >/dev/null
done
echo "== screen's arguments: a repeated flag or a stray word is a usage error"
for a in "--ghost --ghost" "--lines 3 --lines 4" "--lines" "extra" "--ghost extra"; do
  rs screen suggest $a
  [ "$rc" = 64 ] && ok "screen suggest $a: usage (64)" || bad "screen suggest $a: exit $rc: $out"
done
rs screen suggest --lines abc --ghost
[ "$rc" != 0 ] && grep -q -- "--lines takes a nonnegative integer: 'abc'" <<<"$out" && ok "a bad --lines value keeps its message" || bad "--lines abc: exit $rc: $out"
echo "== capabilities names screen-ghost"
rs capabilities
grep -qx 'screen-ghost' <<<"$out" && ok "capabilities has screen-ghost" || bad "capabilities: $out"

rs_summary
