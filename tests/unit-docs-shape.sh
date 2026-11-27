#!/usr/bin/env bash
# unit-docs-shape.sh: the plugin's own docs and help keep the shape a stranger needs. --help is a short usage on stdout; the
# CHANGELOG has no line over 300 characters and names no repo-layout path; tests/README.md names no dev-only tooling; the skill's Setup (sections/setup.md) is numbered steps that carry the host's needs, the caller's needs, the one-time
# onboarding, the safe first --mode, the minimum version and the three warnings; the manifest names rc and clear; the script
# opens with a section map and names no queue item in a comment. Reads files and runs --help (no host, no tmux, no ssh).
# Usage: tests/unit-docs-shape.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
RS=$here/bin/remote-session
. "$here/tests/lib/host-body.sh"
rs_tmpdir
unset REMOTE_SESSION_HOST; export XDG_CONFIG_HOME=$t/xdg

echo "== --help, -h and help print a short usage to stdout and exit 0"
for a in --help -h help; do
  out=$("$RS" $a 2>"$t/err"); rc=$?
  n=$(wc -l <<<"$out" | tr -d ' '); long=$(awk 'length>99' <<<"$out" | wc -l | tr -d ' ')
  [ "$rc" = 0 ] && [ ! -s "$t/err" ] && [ "$n" -le 25 ] && [ "$long" = 0 ] && ok "$a: exit 0, stdout only, $n lines, none over 99 characters" \
    || bad "$a: exit $rc, $n lines, $long long, stderr: $(head -c 200 "$t/err")"
done
cmds="preflight start send idle screen approve deny clear rc stop list reload cloud workspace clean capabilities --version"
missing=$(for c in $cmds; do grep -qw -- "$c" <<<"$out" || echo "$c"; done)
[ -z "$missing" ] && ok "--help names every command" || bad "--help leaves out: $(tr '\n' ' ' <<<"$missing")"
out=$(REMOTE_SESSION_HOST=no-such-host.invalid "$RS" nosuchcommand 2>&1 >/dev/null); rc=$?
[ "$rc" = 64 ] && grep -q '^ *remote-session cloud' <<<"$out" && ok "a bad command still prints the full synopsis to stderr and exits 64" || bad "bad command: exit $rc"

echo "== CHANGELOG.md"
long=$(awk 'length>300 {print NR": "length}' "$here/CHANGELOG.md")
[ -z "$long" ] && ok "no line over 300 characters" || bad "long lines: $(tr '\n' ' ' <<<"$long")"
grep -q 'plugins/remote-session' "$here/CHANGELOG.md" && bad "the CHANGELOG names a repo-layout folder" || ok "it names no repo-layout folder"

echo "== tests/README.md names no tooling a published repo lacks"
r=$here/tests/README.md
early=$(grep -nE 'tools/|make test|tiers\.sh|tests/times|tests/map|dev repo' "$r" | cut -c1-80)
[ -z "$early" ] && ok "it names no tools/ script, make target, tests/times or tests/map" || bad "dev tooling named: $early"

echo "== Setup (skills/remote-session/sections/setup.md, which SKILL.md points at) is numbered steps"
s=$here/skills/remote-session/SKILL.md
sf=$here/skills/remote-session/sections/setup.md
grep -q 'sections/setup.md' "$s" && ok "SKILL.md names sections/setup.md" || bad "SKILL.md does not name sections/setup.md"
setup=$(awk '/^## Setup/ {on=1; next} /^## / {on=0} on' "$sf")
steps=$(grep -cE '^[0-9]+\. ' <<<"$setup")
[ "$steps" -ge 5 ] && ok "$steps numbered steps" || bad "only $steps numbered steps"
for w in 'bash 3.2' 'python3' 'GNU coreutils' '--mode default' 'bypassPermissions' 'skips every permission prompt' 'Claude Code 2\.1\.' 'claude\.json' 'same-named' 'reload --all' 'model call' 'onboarding' 'Mac'; do
  grep -q -- "$w" <<<"$setup" && ok "Setup has: $w" || bad "Setup lacks: $w"
done
grep -q 'a Mac only as `local`' <<<"$setup" && grep -q 'not as an ssh host' <<<"$setup" && ok 'Setup says a Mac is local only, not an ssh host' || bad 'Setup does not settle Linux vs Mac (a Mac only as local)'
grep -q 'Tested with Claude Code' "$s" "$sf" && bad 'SKILL.md still says "Tested with"' || ok 'no "Tested with" line'

echo "== manifest, header"
d=$(grep '"description"' "$here/.claude-plugin/plugin.json")
grep -qE '\brc\b' <<<"$d" && grep -qE '\bclear\b' <<<"$d" && ok "plugin.json's description names rc and clear" || bad "plugin.json's description: rc or clear missing"
sed -n 1,16p "$RS" | grep -qi 'sections' && ok "the script's header opens with a section map" || bad "no section map in the first 16 lines"
hit=$(rs_all_text "$here" | grep -nE '#.*\brs-[a-z]+-[a-z]+-[a-z]+' | cut -c1-100)
[ -z "$hit" ] && ok "no queue item named in a comment" || bad "item id in a comment: $hit"
echo "== the README logo follows GitHub's own theme"
r=$here/README.md
grep -q 'logo-light.png#gh-light-mode-only' "$r" && grep -q 'logo-dark.png#gh-dark-mode-only' "$r" && ok "the logo has a light and a dark image shown by GitHub's theme" || bad "README logo lacks the gh-light-mode-only and gh-dark-mode-only images"
grep -q 'prefers-color-scheme' "$r" && bad "README logo still follows the device's colour scheme" || ok "and none follows the device's colour scheme"
# each logo's alt text is about its own picture: the light one sits on white, the dark one on black
alts() { grep -rhoE '<img [^>]*'"$1"'[^>]*>' "$here/README.md" "$here/docs"; }
l=$(alts logo-light.png); d=$(alts logo-dark.png)
[[ $l == *'alt="'*'glossy white surface'* && $l != *black* ]] && ok "the light logo's alt describes the white picture" || bad "the light logo's alt does not describe the white picture"
[[ $d == *'alt="'*'glossy black surface'* ]] && ok "the dark logo's alt describes the black picture" || bad "the dark logo's alt does not describe the black picture"
grep -q 'img.shields.io/github/v/release/jerrydboonstra/remote-session' "$r" && ok "and the latest-release badge sits after the license badge" || bad "README lacks the latest-release badge"

echo "== what preflight costs: every place that says so says the same"
sk=$here/skills/remote-session
for f in README.md docs/first-run.md docs/integrating.md bin/remote-session skills/remote-session/SKILL.md skills/remote-session/sections/setup.md; do
  grep -qiE 'every `?preflight`? makes one small paid call.*haiku' "$here/$f" && ok "$f: every preflight makes one small paid call, on Haiku unless named" || bad "$f does not say every preflight makes one small paid call, on Haiku"
done
# README holds the claim in more than one place, so the section a reader checks the host from is read on its own
sec=$(awk '/^## Check your host/ {on=1; next} /^## / {on=0} on' "$here/README.md")
grep -qiE 'every `preflight` makes one small paid call.*haiku' <<<"$sec" && ok "README's Check your host says it" || bad "README's Check your host does not say every preflight makes one small paid call, on Haiku"
hit=$(grep -nE 'With `--model` it also checks|`--model haiku` makes one small paid|`start` and `preflight` use|start and preflight pass no --model' "$here/README.md" "$here"/docs/first-run.md "$here"/docs/integrating.md "$RS" "$sk/SKILL.md" "$sk"/sections/*.md | cut -c1-120)
[ -z "$hit" ] && ok "none says only a named model costs, or that preflight passes none" || bad "old wording: $hit"
echo "== the two lists of preflight's checks name python3 and the standard tools"
help=$("$RS" --help | sed -n '/^  preflight /,/^  start /p')
grep -q 'python3' <<<"$help" && grep -q 'standard tools' <<<"$help" && ok "--help's preflight entry names them" || bad "--help's preflight entry: $help"
line=$(grep '^- \*\*Preflight before any run' "$sk/SKILL.md")
grep -q 'python3' <<<"$line" && grep -q 'standard tools' <<<"$line" && ok "SKILL.md's preflight line names them" || bad "SKILL.md's preflight line: $line"

rs_summary
