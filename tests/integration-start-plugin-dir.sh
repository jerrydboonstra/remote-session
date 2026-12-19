#!/usr/bin/env bash
# integration-start-plugin-dir.sh: `start --plugin-dir PATH` (repeatable) passes claude's own --plugin-dir, over ssh and in local
# mode, in order, each path one argument; a relative or missing path, a ninth one and the status mod's own folder are refused with
# nothing made; a claude or a host that refuses the flag gets one restart without it, each dropped path named; cloud refuses it;
# capabilities, the skill and the README name it. A fake claude records its arguments in a throwaway tmux server (TMUX_TMPDIR,
# its own HOME) and a fake ssh runs the host script here. Runs offline. Usage: tests/integration-start-plugin-dir.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
command -v tmux >/dev/null 2>&1 || { echo "needs tmux, the throwaway server this test runs claude in"; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
here=$root/bin
rs_tmpdir tmux
unset TMUX REMOTE_SESSION_MODEL XDG_CONFIG_HOME; export HOME=$t/home PATH=$t/bin:$PATH REMOTE_SESSION_HOST=fake-host
mkdir -p "$HOME/runs" "$HOME/.local/state/remote-session" "$t/bin" "$t/plug" "$t/sp ace \$x"
echo "export PATH=$t/bin:\$PATH" > "$HOME/.bash_profile"
rs_trust_stub
S=$HOME/.local/state/remote-session
echo "9.9.9 (fake)" > "$S/live-passed-version"
rs_fake_ssh
# as a session: counts the launch, records its arguments, logs SessionStart and draws a prompt. With $t/refuse holding
# "unknown" or "managed" it refuses --plugin-dir in claude's words and exits
rs_fake_claude "$t/bin/claude" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
  --version) echo "9.9.9 (fake)" ;;
  --cloud|*--cloud*) echo cloud >> "$t/clouds" ;;
  *) echo launch >> "$t/launches"
     if [ -e "$t/refuse" ]; then case " \$* " in *" --plugin-dir "*)
       if [ "\$(cat "$t/refuse")" = unknown ]; then echo "error: unknown option '--plugin-dir'"
       else echo "Error: --plugin-dir is disabled by your organization's managed settings (disableSideloadFlags)."; fi
       exit 1 ;; esac; fi
     printf '%s\n' "\$@" > "$t/args"
     echo "\$(date +%s) SessionStart" >> "\$RS_EVENTS"
     printf '❯ \n\n  ⏸ manual mode on\n'
     exec sleep 600 ;;
esac
EOS
rs() { out=$("$here/remote-session" "$@" 2>&1); rc=$?; }
# dirs: the values claude got after each --plugin-dir, one a line
dirs() { awk 'p { print; p = 0; next } $0 == "--plugin-dir" { p = 1 }' "$t/args" 2>/dev/null; }
nothing_made() { ! tmux has-session -t "=rs-$1" 2>/dev/null && [ -z "$(ls "$S/$1".* 2>/dev/null)" ] && [ ! -e "$S/reply-hooks.json" ] && [ ! -e "$S/hook.sh" ]; }

echo "== refused before anything is made"
for bad_path in rel/path "" $'/a\nb'; do
  rs start bad run --mode default --plugin-dir "$bad_path"
  [ "$rc" = 64 ] && grep -qF -- "--plugin-dir takes an absolute path on the host: '${bad_path%%$'\n'*}" <<<"$out" && ok "a relative, empty or two-line path: 64" || bad "path '$bad_path': exit $rc: $out"
done
args=(); for i in 1 2 3 4 5 6 7 8 9; do args+=(--plugin-dir "$t/plug"); done
mkdir -p "$t/sshlog"; printf '%s\n' '#!/usr/bin/env bash' "echo called >> '$t/ssh.calls'" > "$t/sshlog/ssh"; chmod +x "$t/sshlog/ssh"
out=$(PATH=$t/sshlog:$PATH "$here/remote-session" start bad run --mode default "${args[@]}" 2>&1); rc=$?
[ "$rc" = 64 ] && grep -qF -- "--plugin-dir takes at most 8 paths" <<<"$out" && [ ! -e "$t/ssh.calls" ] && ok "a ninth path: 64, before any ssh" || bad "nine: exit $rc: $out"
echo x > "$t/file.txt"
for p in "$t/nothere" "$t/file.txt"; do
  rs start bad run --mode default --plugin-dir "$p"
  [ "$rc" = 5 ] && grep -qF -- "--plugin-dir $p is not a directory or .zip on fake-host; nothing was started" <<<"$out" && nothing_made bad \
    && ok "missing, or a file that is no .zip: refused, nothing made" || bad "$p: exit $rc: $out"
done
rs start bad run --mode default --plugin-dir "$S/mod"
[ "$rc" = 5 ] && grep -qF "is remote-session's own status mod; nothing was started" <<<"$out" && nothing_made bad && ok "the status mod's folder: refused" || bad "mod: exit $rc: $out"

echo "== claude gets each path as one argument, in order, after the mod's"
echo z > "$t/plug.zip"
for h in fake-host local; do
  rm -f "$t/args"
  REMOTE_SESSION_HOST=$h rs start two run --mode default --plugin-dir "$t/plug" --plugin-dir "$t/sp ace \$x" --plugin-dir "$t/plug.zip"
  [ "$rc" = 0 ] && [ "$(dirs)" = "$(printf '%s\n' "$S/mod" "$t/plug" "$t/sp ace \$x" "$t/plug.zip")" ] && ok "$h: three paths, in order" || bad "$h: exit $rc: $out; dirs: $(dirs)"
  [[ $(head -1 <<<"$out") == "started two in "* ]] && [ "$(grep '^  plugin-dir: ' <<<"$out")" = "$(printf '  plugin-dir: %s\n' "$t/plug" "$t/sp ace \$x" "$t/plug.zip")" ] \
    && ok "$h: start names each loaded path after the started line" || bad "$h output: $out"
  REMOTE_SESSION_HOST=$h rs stop two
done

echo "== without the flag nothing changes"
rm -f "$t/args"
rs start none run --mode default
[ "$rc" = 0 ] && [ "$(dirs)" = "$S/mod" ] && [[ $out == "started none in "* ]] && ! grep -q 'plugin-dir' <<<"$out" && [ ! -e "$S/none.settings.json" ] && [ ! -e "$S/none.workspace" ] && ok "only the mod's flag, no plugin-dir line" || bad "none: exit $rc: $out; dirs: $(dirs)"
rs stop none
rs capabilities
grep -qx plugin-dir <<<"$out" && ok "capabilities lists plugin-dir" || bad "capabilities: $out"

echo "== a refusal by claude or the host: one restart without it, each dropped path named"
for kind in "unknown|this claude doesn't take --plugin-dir" "managed|this host's managed settings refuse --plugin-dir"; do
  echo "${kind%%|*}" > "$t/refuse"; rm -f "$t/args" "$t/launches"
  began=$(date +%s); rs start ref run --mode default --plugin-dir "$t/plug" --plugin-dir "$t/plug.zip"; took=$(( $(date +%s) - began ))
  [ "$rc" = 0 ] && [ -s "$t/args" ] && [ -z "$(dirs)" ] && [ "$(grep -c . "$t/launches")" = 2 ] && [ "$took" -lt 40 ] && ok "${kind%%|*}: up after one restart, without the flag" || bad "${kind%%|*}: exit $rc after ${took}s: $out; dirs: $(dirs)"
  [ "$(grep '^  plugin-dir dropped: ' <<<"$out")" = "$(printf "  plugin-dir dropped: %s (${kind#*|})\n" "$t/plug" "$t/plug.zip")" ] && ! grep -q '^  plugin-dir: ' <<<"$out" \
    && ok "${kind%%|*}: one dropped line per path" || bad "${kind%%|*} lines: $out"
  rs stop ref
done
rm -f "$t/refuse"

echo "== cloud takes no --plugin-dir"
rs cloud c run --model opus --plugin-dir "$t/plug" "a prompt"
[ "$rc" = 64 ] && grep -qF -- "--plugin-dir does not apply to a cloud session (it runs on claude.ai, not on a host)" <<<"$out" && [ ! -e "$t/clouds" ] && ok "cloud: 64, saying why, no claude --cloud" || bad "cloud: exit $rc: $out"

echo "== the skill and the README name it"
bullet=$(grep -F -- '`--plugin-dir PATH`' "$root/skills/remote-session/sections/start-options.md")
grep -q 'on the host' <<<"$bullet" && grep -q 'silently replaces' <<<"$bullet" && ok "the skill's bullet: the flag, the host-path rule, the silent replacement" || bad "bullet: $bullet"
line=$(grep -F -- '--plugin-dir' "$root/README.md")
grep -q 'on the host' <<<"$line" && grep -q 'silently replaces' <<<"$line" && ok "the README says the same" || bad "README: $line"
rs_summary
