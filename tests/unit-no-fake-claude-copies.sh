#!/usr/bin/env bash
# unit-no-fake-claude-copies.sh: every fake claude an offline test uses comes from the helpers in tests/lib/common.sh
# (rs_claude_copy, rs_fake_claude). A fake claude is any file whose name is `claude`, or a version (9.9.9), however it is made:
# written (a redirect, tee, dd of=), copied (cp, mv, install, rsync), linked (ln) or touched. This fails when an offline script
# under plugins/*/tests/ makes one itself, and prints each line. live.sh and cloud-live.sh drive a real claude and are out of
# scope. Names like .claude.json, .claude-plugin and claude-opus-5-5 are not fakes, nor is a call that only names the file
# (chmod, exec, a path handed to a helper, a copy made from it). It reads text, so a fake made by another language (python
# writing the file), a name held in a variable (N=claude) or built in pieces, and a path with a space in it go unseen; it scans
# plugins/*/tests/*.sh only. Runs offline, starts no tmux, ssh or claude. Usage: tests/unit-no-fake-claude-copies.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
self=$(basename "$0")
here=$(cd "$(dirname "$0")" && pwd)
# test_dirs: the folders of offline scripts to scan. The plugin root is the folder above this one. In the development repo's layout
# that root's parent's parent holds plugins/<this plugin>: scan every plugin's tests/. Otherwise the plugin is its own repo (an
# export): scan its own tests/ only. tests_of <dir>: the scripts of a folder the scan reads (not this guard, live.sh, cloud-live.sh).
test_dirs() {
  local h=$1 plugin top
  plugin=$(basename "$(cd "$h/.." && pwd)"); top=$(cd "$h/../../.." 2>/dev/null && pwd)
  if [ -n "$top" ] && [ "$top/plugins/$plugin" -ef "$h/.." ]; then printf '%s\n' "$top"/plugins/*/tests; else printf '%s\n' "$h"; fi
}
tests_of() {
  local f
  for f in "$1"/*.sh; do
    [ -e "$f" ] || continue
    case $(basename "$f") in live.sh|cloud-live.sh|"$self") continue ;; esac
    printf '%s\n' "$f"
  done
}
rs_tmpdir
# a path whose last part is `claude` or a version number, quoted or not
namepath='[^[:space:]<>|;&"'"'"']*/(claude|[0-9]+\.[0-9]+\.[0-9]+)'
name="$namepath"'["'"'"']?([[:space:];|&)]|$)'
# a command makes the file only when the name is its last argument (the destination), so a copy FROM claude is not flagged
last="$namepath"'["'"'"']?([[:space:]]+[0-9]*>[^;|&)]*)?[[:space:]]*([;|&)]|$)'
redirect="(>>?|>\\||&>|of=)[[:space:]]*[\"']?$name"
command="(^|[;&|({\`]|\\$\\(|then|do|else)[[:space:]]*(command[[:space:]]+)?(cp|mv|ln|install|tee|touch|dd|rsync)[[:space:]][^;|&]*$last"
# scan <tests dir> <root>: "<script>:<line>:<text>" for each line of an offline script that makes a fake claude
scan() {
  local f hits
  for f in $(tests_of "$1"); do
    hits=$(grep -nE -e "$redirect" -e "$command" "$f" | grep -vE '^[0-9]+:[[:space:]]*#' || true)
    [ -z "$hits" ] || printf '%s\n' "$hits" | sed "s|^|${f#"$2"/}:|"
  done
}

echo "== the scan finds each way to make a fake claude, and leaves the rest"
tree=$t/tree/plugins/p/tests
mkdir -p "$tree"
# NAME and VER stand for claude and 9.9.9 here, so this script holds no line of its own that the scan would read
mk() { body=${2//NAME/claude}; body=${body//VER/9.9.9}; printf '#!/usr/bin/env bash\n%s\n' "$body" > "$tree/$1.sh"; }
mk cp-name        'cp "$(command -v cat)" "$t/cat/NAME"'
mk cp-version     'cp "$x" "$t/sleeper/VER"'
mk ln-name        'ln -s "$(command -v bash)" "$t/sh/NAME"'
mk heredoc        'cat > "$t/bin/NAME" <<EOS
echo hi
EOS'
mk printf-redir   'printf "#!/bin/sh\n" > "$t/bin/NAME"'
mk tee-name       'echo x | tee -a "$t/bin/NAME"'
mk after-then     'if true; then cp a "$t/bin/NAME"; fi'
mk after-else     'if true; then :; else cp a "$t/bin/NAME"; fi'
mk after-do       'for x in a; do cp a "$t/bin/NAME"; done'
mk subshell       '( cp a "$t/bin/NAME" )'
mk substitution   'x=$(cp a "$t/bin/NAME")'
mk command-cp     'command cp a "$t/bin/NAME"'
mk touch-name     'touch "$t/bin/NAME"'
mk mv-name        'mv a "$t/bin/NAME"'
mk install-name   'install -m 755 a "$t/bin/NAME"'
mk rsync-name     'rsync a "$t/bin/NAME"'
mk amp-redir      'echo x &> "$t/bin/NAME"'
mk clobber        'echo x >| "$t/bin/NAME"'
mk dd-of          'dd if=a of="$t/bin/NAME"'
mk ok-helper      'rs_fake_claude "$t/bin/NAME" <<EOS
echo hi
EOS
rs_claude_copy sleep "$t/sleeper/NAME" "$t/sleeper/VER"
chmod +x "$t/bin/NAME"
exec "$t/sleeper/NAME" 600'
mk ok-use         'cp "$t/bin/NAME" "$t/saved"
ln -s "$t/bin/NAME" "$t/link"
cp a "$t/bin/NAME.bak"'
mk ok-names       'cat > "$HOME/.claude.json" <<JSON
{}
JSON
mkdir -p "$base/.claude/worktrees/x" "$t/.claude-plugin"
echo "claude-opus-5-5" > "$t/model"
# cp a "$t/bin/NAME" in a comment'
printf '#!/usr/bin/env bash\ncp a "$t/bin/%s"\n' claude > "$tree/live.sh"
printf '#!/usr/bin/env bash\ncp a "$t/bin/%s"\n' claude > "$tree/cloud-live.sh"
out=$(scan "$tree" "$t/tree")
made='cp-name cp-version ln-name heredoc printf-redir tee-name after-then dd-of after-else after-do subshell substitution command-cp touch-name mv-name install-name rsync-name amp-redir clobber'
for s in $made; do
  grep -q "tests/$s.sh:" <<<"$out" && ok "it names $s.sh" || bad "it does not name $s.sh: $out"
done
for s in ok-helper ok-use ok-names live cloud-live; do
  grep -q "tests/$s.sh:" <<<"$out" && bad "it names $s.sh, which makes no fake claude (or is out of scope)" || ok "it leaves $s.sh alone"
done
for s in $made; do rm -f "$tree/$s.sh"; done
[ -z "$(scan "$tree" "$t/tree")" ] && ok "a tree whose fakes all come from the helpers is clean" || bad "a clean tree reads as: $(scan "$tree" "$t/tree")"

echo "== the layout is chosen by where the guard sits: the development repo or an exported repo"
sk=$t/sk/plugins/p; mkdir -p "$sk/tests" "$t/sk/plugins/q/tests"
[ "$(test_dirs "$sk/tests" | sort | tr '\n' ' ')" = "$t/sk/plugins/p/tests $t/sk/plugins/q/tests " ] \
  && ok "inside the development repo it scans every plugin's tests/" || bad "skills layout scans: $(test_dirs "$sk/tests" | tr '\n' ' ')"
exp=$t/exp; mkdir -p "$exp/tests"
[ "$(test_dirs "$exp/tests")" = "$exp/tests" ] \
  && ok "in an exported repo it scans its own tests/ only" || bad "exported layout scans: $(test_dirs "$exp/tests" | tr '\n' ' ')"
: > "$exp/tests/$self"
[ "$(tests_of "$exp/tests" | wc -l | tr -d ' ')" = 0 ] \
  && ok "an empty tests/ (the guard alone) scans 0 files, which fails below" || bad "the guard counted itself"
printf '#!/usr/bin/env bash\ncp a "$t/bin/%s"\n' claude > "$exp/tests/bad.sh"
printf '#!/usr/bin/env bash\ntrue\n' > "$exp/tests/fine.sh"
[ "$(tests_of "$exp/tests" | wc -l | tr -d ' ')" = 2 ] && [ -n "$(scan "$exp/tests" "$exp")" ] \
  && ok "an exported tests/ is scanned and a fake claude in it is named" || bad "exported scan: $(scan "$exp/tests" "$exp")"

echo "== no offline script makes its own fake claude"
hits=; n=0
while read -r d; do
  n=$((n + $(tests_of "$d" | wc -l)))
  hits+=$(scan "$d" "$(dirname "$d")")$'\n'
done < <(test_dirs "$here")
hits=$(printf '%s' "$hits" | grep -v '^$' || true)
echo "scanned $n files"
[ "$n" -gt 0 ] && ok "it scanned $n files" || bad "it scanned 0 files: there is nothing to check"
[ -z "$hits" ] && ok "every fake claude under the scanned tests/ comes from the helpers" \
  || bad "$(printf '%s\n' "$hits" | wc -l | tr -d ' ') lines make a fake claude outside the helpers, in: $(printf '%s\n' "$hits" | cut -d: -f1 | xargs -n1 basename | sort -u | tr '\n' ' '); first: $(head -1 <<<"$hits" | cut -c1-150)"

rs_summary
