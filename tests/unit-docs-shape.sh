#!/usr/bin/env bash
# unit-docs-shape.sh: the plugin's own docs and help keep the shape a stranger needs. --help is a short usage on stdout; the
# CHANGELOG has no line over 300 characters and names no repo-layout path; tests/README.md names no dev-only tooling; the skill's Setup (sections/setup.md) is numbered steps that carry the host's needs, the caller's needs, the one-time
# onboarding, the safe first --mode, the minimum version and the three warnings; the README's Set up is the prompt, with the rest of setup in docs/setup.md; the manifest names rc and clear; the script
# opens with a section map and names no queue item in a comment; the README's Safety is short and no README section is longer than How it works; docs/cleanup.md (what it leaves) is linked from the README and the neckbeard report. Reads files and runs --help (no host, no tmux, no ssh).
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
echo "== one wording for old versions, and every tested-on version is the newest capture"
# the newest Claude Code version among tests/fixtures-dialog: file names and the banner on each screen
newest=$( { ls "$here/tests/fixtures-dialog"; grep -h 'Claude Code v' "$here"/tests/fixtures-dialog/*.screen; } | grep -oE '2\.[0-9]+\.[0-9]+' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)
# every file but .git, the fixtures, the published report (pinned to its release), the CHANGELOG's history and the test scripts
claimfiles=$(cd "$here" && find . -type f ! -path './.git/*' ! -path './tests/fixtures-*' ! -path './docs/neckbeard-report.md' ! -name CHANGELOG.md ! -path './tests/*.sh' ! -name '*.png')
old=$(cd "$here" && grep -n 'older versions are untested' $claimfiles | cut -c1-80)
[ -z "$old" ] && ok 'no "older versions are untested"' || bad "old wording: $old"
claims=$(cd "$here" && grep -ohiE '(tested on( claude code)?|tested version is) 2\.[0-9]+\.[0-9]+' $claimfiles)
n=$(grep -c . <<<"$claims")
stale=$(grep -v " ${newest//./\\.}\$" <<<"$claims")
[ -n "$newest" ] && [ "$n" -ge 3 ] && [ -z "$stale" ] && ok "$n tested-on claims, all $newest" || bad "newest capture $newest, claims: $(tr '\n' ' ' <<<"$claims")"
rcnew=$(ls "$here"/tests/fixtures-dialog/rc-*.screen | xargs grep -h 'Claude Code v' | grep -oE '2\.[0-9]+\.[0-9]+' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)
grep -qF "rc-*.screen\`, the newest from $rcnew" "$here/tests/README.md" && ok "tests/README.md names the newest rc capture, $rcnew" || bad "tests/README.md does not name the newest rc capture $rcnew"

echo "== the README logo follows GitHub's own theme"
r=$here/README.md
# Check every HTML picture address, including each srcset candidate. Only links to
# picture files count here. A badge can still link to a local page or LICENSE.
if python3 - "$r" <<'PY'
from html.parser import HTMLParser
import re
import sys
from urllib.parse import urlsplit

def check(address, link=False):
    url = urlsplit(address.strip())
    if link and not url.path.lower().endswith((".png", ".svg", ".webp", ".jpg", ".jpeg", ".gif", ".avif", ".bmp", ".ico")):
        return
    if url.scheme not in ("http", "https") or not url.hostname or url.hostname == "raw.githubusercontent.com":
        print("  picture:", address)
        errors.append(address)

class Pictures(HTMLParser):
    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            value = value or ""
            if (tag, name) == ("img", "src"):
                check(value)
            elif (tag, name) == ("source", "srcset"):
                for candidate in value.split(","):
                    check(candidate.split()[0] if candidate.strip() else "")
            elif (tag, name) == ("a", "href"):
                check(value, link=True)

errors = []
with open(sys.argv[1], encoding="utf-8") as readme:
    text = readme.read()
Pictures().feed(text)
for address in re.findall(r"\]\(\s*<?([^\s)>]+)", text):
    check(address, link=True)
sys.exit(bool(errors))
PY
then
  ok "no README picture is relative or on raw.githubusercontent.com"
else
  bad "a README picture is relative or on raw.githubusercontent.com"
fi

pictures=https://jerryboonstra.com/readme
# The theme marker belongs on the link to the very same picture, not on the image.
linked_picture() {
  local url=$1 mode=$2
  grep -oE '<a href="[^"]+"><img src="[^"]+" [^>]*></a>' |
    grep -F "<a href=\"$url#gh-$mode-mode-only\"><img src=\"$url\" "
}
logo=$(sed -n 1p "$r")
if linked_picture "$pictures/remote-session/logo-light-v1.png" light <<<"$logo" >/dev/null &&
  linked_picture "$pictures/remote-session/logo-dark-v1.png" dark <<<"$logo" >/dev/null; then
  ok "the logo has a light and a dark image shown by GitHub's theme"
else
  bad "README logo lacks the linked light and dark images"
fi
sed -n 1p "$r" | grep -q 'prefers-color-scheme' && bad "README logo still follows the device's colour scheme" || ok "and none follows the device's colour scheme"
# the logo is cropped to the glasses and shown smaller than the 280 of the uncropped square picture
widths=$(sed -n 1p "$r" | grep -o 'width="[0-9]*"' | tr -dc '0-9\n')
w1=$(sed -n 1p <<<"$widths") w2=$(sed -n 2p <<<"$widths")
[ -n "$w1" ] && [ "$w1" = "$w2" ] && [ "$w1" -lt 280 ] && ok "both logo images are $w1 wide (under 280)" || bad "logo widths are not equal and under 280: $(tr '\n' ' ' <<<"$widths")"
# a PNG's width and height are the first two fields of its IHDR chunk; the uncropped canvas was square
for f in logo-light.png logo-dark.png; do
  size=$(python3 -c 'import struct, sys; print("%d %d" % struct.unpack(">II", open(sys.argv[1], "rb").read(24)[16:]))' "$here/assets/$f")
  read -r pw ph <<<"$size"
  [ -n "$pw" ] && [ "$pw" != "$ph" ] && ok "$f is cropped (${pw}x$ph)" || bad "$f is still the square canvas: $size"
done
# each logo's alt text names the glasses and nothing the crop removed (no surface, no reflection)
alts() { grep -rhoE '<img [^>]*'"$1"'[^>]*>' "$here/README.md" "$here/docs"; }
for f in logo-light-v1.png logo-dark-v1.png; do
  a=$(alts "$f")
  [[ $a == *'alt="A pair of white 3D glasses with see-through red and blue gel lenses."'* && $a != *reflection* && $a != *surface* ]] && ok "$f's alt describes the glasses alone" || bad "$f's alt is not the glasses alone"
done
grep -q 'img.shields.io/github/v/release/jerrydboonstra/remote-session' "$r" && ok "and the latest-release badge is there" || bad "README lacks the latest-release badge"

echo "== How it works is a drawn light and dark picture, and the logo credit is imagegen's tile"
grep -q '^```mermaid' "$r" && bad "README still has a mermaid block (GitHub's zoom buttons cover it)" || ok "no mermaid block"
sec=$(awk '/^## How it works$/ {on=1; next} /^## / {on=0} on' "$r")
for v in light dark; do
  linked_picture "$pictures/remote-session/how-it-works-$v-v2.svg" "$v" <<<"$sec" | grep -qE 'alt="[^"]{60,}"' && [ -f "$here/assets/how-it-works-$v.svg" ] \
    && ok "How it works shows the $v picture, with alt text" || bad "How it works lacks the $v picture, its alt text or its file"
done
[ -f "$here/assets/how-it-works.mmd" ] && ok "the diagram's mermaid source is kept" || bad "assets/how-it-works.mmd is missing"
alts=$(grep -o 'alt="How it works\.[^"]*"' <<<"$sec")
gone=$(for f in "$here"/lib/*.sh; do
  l=lib/${f##*/}
  for p in assets/how-it-works.mmd assets/how-it-works-light.svg assets/how-it-works-dark.svg; do grep -qF -- "$l" "$here/$p" || printf '%s:%s ' "$p" "$l"; done
  [ "$(grep -cF -- "$l" <<<"$alts")" = 2 ] || printf 'README-alt:%s ' "$l"
done)
[ -z "$gone" ] && ok "the drawing, its source and both alt texts name every lib file" || bad "the drawing leaves out: $gone"
tile=$(sed -n '/<picture>/,/<\/picture>/p' "$r" | grep -oE '(srcset|src)="[^"]+"')
expected="srcset=\"$pictures/imagegen/built-with-imagegen-dark-v1.svg\"
src=\"$pictures/imagegen/built-with-imagegen-light-v1.svg\""
if [ "$tile" = "$expected" ]; then
  ok "the tile has both versioned imagegen pictures"
else
  bad "the tile's pictures: $tile"
fi

# one badge row, in this order: release, license, CI, CodeQL, then the neckbeard report last
order=$(grep -m1 '^\[!\[release\]' "$r" | grep -o '\[!\[[A-Za-z]*' | sed 's/^\[!\[//' | paste -sd'|' -)
[ "$order" = 'release|license|CI|CodeQL|neckbeard' ] && ok "the badge row is release, license, CI, CodeQL, neckbeard" || bad "badge row: $order"
cq='https://github.com/jerrydboonstra/remote-session/actions/workflows/github-code-scanning/codeql'
grep -qF "[![CodeQL]($cq/badge.svg)]($cq)" "$r" && ok "the CodeQL badge shows and links the code scanning workflow" || bad "README lacks the CodeQL badge"

echo "== the README's sections, their order and its length"
want='Set up|Use it from your agent|Features|How it works|Why not just ssh and tmux?|More setup|Next steps|Safety|Contributing and license'
got=$(sed -n 's/^## //p' "$here/README.md" | paste -sd'|' -)
[ "$got" = "$want" ] && ok "the ## headings are the nine, in order" || bad "## headings: $got"
n=$(wc -l < "$here/README.md" | tr -d ' ')
[ "$n" -ge 90 ] && [ "$n" -le 125 ] && ok "$n lines (90 to 125)" || bad "README.md is $n lines, not 90 to 125"
sec=$(awk '/^## Use it from your agent$/ {on=1; next} /^## / {on=0} on' "$here/README.md")
bullets=$(grep '^- ' <<<"$sec")
labels=$(sed -n 's/^- \*\*\([^*]*\)\*\*.*/\1/p' <<<"$bullets" | paste -sd'|' -)
[ "$labels" = 'Check first:|Start:|Talk to it:|Watch it:|Finish:' ] && [ "$(grep -c . <<<"$bullets")" = 5 ] && ok "the commands are five bullets, by phase, in order" || bad "command bullets: $labels"
for c in preflight start cloud send approve deny idle screen list stop; do
  grep -qF -- "\`$c\`" <<<"$bullets" && ok "the command bullets name $c" || bad "the command bullets do not name $c"
done
grep -q '^|' <<<"$sec" && bad "Use it from your agent still has a table" || ok "and no table"
feat=$(awk '/^## Features$/ {on=1; next} /^## / {on=0} on' "$here/README.md" | sed -n 's/^- \*\*\([^*]*\)\*\*.*/\1/p' | paste -sd'|' -)
case "$(tr -cd '|' <<<"$feat" | wc -c | tr -d ' ') $feat" in
  "5 Git worktrees"*"|One-session settings and plugins"*"|Opening prompts"*"|Stuck states"*"|Codex sessions"*"|Cloud sessions"*) ok "Features has its six bullets, in order" ;;
  *) bad "Features bullets: $feat" ;;
esac
for l in skills/remote-session/SKILL.md docs/integrating.md; do
  grep -qF -- "]($l)" <<<"$sec" && ok "Use it from your agent links $l" || bad "Use it from your agent does not link $l"
done
grep -qE '^#+ What it can do' "$here/README.md" && bad 'a "What it can do" heading remains' || ok 'no "What it can do" heading'

echo "== no section outgrows the part that says how it works"
# lines <heading>: the lines of a ## section, its heading included
lines() { awk -v h="## $1" '/^## / {on=($0 == h)} on {n++} END {print n+0}' "$here/README.md"; }
# its diagram is a picture now, one line: count the diagram by the lines of its kept source, as when the README held them
drawn=$(grep -vc '^%%' "$here/assets/how-it-works.mmd")
how=$(( $(lines 'How it works') + drawn )); long=""
while IFS= read -r h; do
  [ "$(lines "$h")" -le "$how" ] || long+="$h ($(lines "$h")); "
done < <(sed -n 's/^## //p' "$here/README.md")
[ "$how" -gt 0 ] && [ -z "$long" ] && ok "none is longer than How it works ($how lines)" || bad "longer than How it works ($how lines): $long"
n=$(lines Safety)
[ "$n" -ge 1 ] && [ "$n" -le 8 ] && ok "Safety is $n lines (8 or fewer)" || bad "Safety is $n lines, not 8 or fewer"

echo "== Set up in the README is the prompt and one short paragraph; the rest is in docs/setup.md, which More setup links"
sec=$(awk '/^## Set up$/ {on=1; next} /^## / {on=0} on' "$here/README.md")
n=$(wc -l <<<"$sec" | tr -d ' ')
[ "$n" -lt 10 ] && ok "Set up is $n lines (under 10)" || bad "Set up is $n lines, not under 10"
grep -q '^> Install the plugin remote-session from the marketplace' <<<"$sec" && ok "Set up holds the prompt to paste" || bad "Set up lacks the prompt to paste"
grep -qF '](#more-setup)' <<<"$sec" && ok "Set up points at More setup" || bad "Set up does not link More setup"
grep -q '^```' <<<"$sec" && bad "Set up holds a command block" || ok "and no command block"
page=$here/docs/setup.md
got=$(sed -n 's/^## //p' "$page" 2>/dev/null | paste -sd'|' -)
[ "$got" = 'Install from a shell|What the host needs|The runs folder|Point it at a host and check it' ] && ok "docs/setup.md has its four parts, in order" || bad "docs/setup.md parts: $got"
sec=$(awk '/^## More setup$/ {on=1; next} /^## / {on=0} on' "$here/README.md")
for a in install-from-a-shell what-the-host-needs the-runs-folder point-it-at-a-host-and-check-it; do
  grep -qF "](docs/setup.md#$a)" <<<"$sec" && ok "More setup links #$a" || bad "More setup does not link docs/setup.md#$a"
done
for w in 'claude plugin marketplace add jerrydboonstra/remote-session' '/reload-plugins' 'Where the command works' 'ssh -o BatchMode=yes <host> true' 'GNU coreutils' 'claude auth login' 'No Mac over ssh' 'REMOTE_SESSION_RUNS' 'echo my-host > ~/.config/remote-session/host' 'remote-session preflight --model haiku' 'folder trust'; do
  grep -qF -- "$w" "$page" 2>/dev/null && ok "docs/setup.md has: $w" || bad "docs/setup.md lacks: $w"
done
# a link to a part of docs/setup.md names a heading that is there
slugs=$(sed -n 's/^## //p' "$page" 2>/dev/null | tr 'A-Z ' 'a-z-')
gone=$(grep -ohE '\]\((docs/)?setup\.md#[a-z0-9-]+\)' "$here/README.md" "$here"/docs/*.md | sed -e 's/.*#//' -e 's/)$//' | while IFS= read -r a; do
  grep -qx -- "$a" <<<"$slugs" || printf '%s ' "$a"
done)
[ -z "$gone" ] && ok "every link to a part of docs/setup.md has its heading" || bad "no such part in docs/setup.md: $gone"
# docs/setup.md may point back at the README's Set up, for the prompt that stayed there
hit=$(grep -n 'README\.md#set-up' "$here"/docs/first-run.md "$here"/docs/by-hand.md "$here"/docs/integrating.md | cut -c1-100)
[ -z "$hit" ] && ok "no page sends a reader to the README's Set up for what moved" || bad "still points at the README's Set up: $hit"

# GitHub's anchor for a heading: lower case, punctuation dropped, spaces to dashes
anchors=$(sed -n 's/^##* //p' "$here/README.md" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9 \n_-' | tr ' ' '-')
gone=$( { grep -ohE '\]\(#[a-z0-9_-]+\)' "$here/README.md"; grep -ohE '\]\(\.\./README\.md#[a-z0-9_-]+\)' "$here"/docs/*.md; } | sed -e 's/.*#//' -e 's/)$//' | while IFS= read -r a; do
  grep -qx -- "$a" <<<"$anchors" || printf '%s ' "$a"
done)
[ -z "$gone" ] && ok "every link to a part of the README has its heading" || bad "no such part in the README: $gone"

echo "== every relative link in the README and the pages it hands off to has its target"
for f in README.md docs/setup.md docs/cleanup.md docs/first-run.md docs/by-hand.md docs/integrating.md lib/README.md; do
  [ -f "$here/$f" ] || { bad "$f is missing"; continue; }
  gone=$(grep -oE '\]\([^) ]+\)' "$here/$f" | sed -e 's/^](//' -e 's/)$//' -e 's/#.*//' | while IFS= read -r l; do
    case $l in (''|http://*|https://*|mailto:*) continue ;; esac
    [ -e "$here/$(dirname "$f")/$l" ] || printf '%s ' "$l"
  done)
  [ -z "$gone" ] && ok "$f: every relative link resolves" || bad "$f links to missing: $gone"
done

echo "== what preflight costs: every place that says so says the same"
sk=$here/skills/remote-session
for f in README.md docs/setup.md docs/first-run.md docs/integrating.md bin/remote-session skills/remote-session/SKILL.md skills/remote-session/sections/setup.md; do
  grep -qiE 'every Claude `?preflight`? makes one small paid call.*haiku' "$here/$f" && ok "$f: every preflight makes one small paid call, on Haiku unless named" || bad "$f does not say every preflight makes one small paid call, on Haiku"
done
# setup.md names preflight in more than one place, so the part a reader checks the host from is read on its own
sec=$(awk '/^## Point it at a host and check it$/ {on=1; next} /^## / {on=0} on' "$here/docs/setup.md")
grep -qiE 'every Claude `preflight` makes one small paid call.*haiku' <<<"$sec" && ok "setup.md's check part says it" || bad "setup.md's check part does not say every preflight makes one small paid call, on Haiku"
hit=$(grep -nE 'With `--model` it also checks|`--model haiku` makes one small paid|`start` and `preflight` use|start and preflight pass no --model' "$here/README.md" "$here"/docs/setup.md "$here"/docs/first-run.md "$here"/docs/integrating.md "$RS" "$sk/SKILL.md" "$sk"/sections/*.md | cut -c1-120)
[ -z "$hit" ] && ok "none says only a named model costs, or that preflight passes none" || bad "old wording: $hit"
echo "== Codex preflight is documented separately from the paid Claude probe"
for f in README.md docs/setup.md docs/integrating.md skills/remote-session/sections/start-options.md; do
  grep -q 'preflight --cli codex' "$here/$f" && ok "$f names the Codex login check" || bad "$f omits the Codex login check"
done
echo "== the two lists of preflight's checks name python3 and the standard tools"
help=$("$RS" --help | sed -n '/^  preflight /,/^  start /p')
grep -q 'python3' <<<"$help" && grep -q 'standard tools' <<<"$help" && ok "--help's preflight entry names them" || bad "--help's preflight entry: $help"
line=$(grep '^- \*\*Preflight before any run' "$sk/SKILL.md")
grep -q 'python3' <<<"$line" && grep -q 'standard tools' <<<"$line" && ok "SKILL.md's preflight line names them" || bad "SKILL.md's preflight line: $line"

echo "== the runs file: the usage text and the skill name it, the order, and another account's <home>/runs"
usage=$(sed -n '/^# Configuration/,/^set -euo/p' "$RS")
for w in 'REMOTE_SESSION_RUNS' 'file `runs`' 'else $HOME/runs' '<home>/runs'; do
  grep -qF -- "$w" <<<"$usage" && ok "usage's Configuration has: $w" || bad "usage's Configuration lacks: $w"
done
for f in SKILL.md sections/setup.md sections/cloud.md; do
  grep -qF 'host'"'"'s `runs` file' "$here/skills/remote-session/$f" && ok "$f names the host's runs file" || bad "$f does not name the host's runs file"
done
for w in 'REMOTE_SESSION_RUNS' 'else `~/runs`' '<home>/runs'; do
  grep -qF -- "$w" "$sf" && ok "setup.md has: $w" || bad "setup.md lacks: $w"
done

echo "== the page on what it leaves is linked from the README and the neckbeard report"
r=$here/README.md c=$here/docs/cleanup.md n=$here/docs/neckbeard-report.md
grep -qx '# What remote-session leaves on your machines, and how to remove it' "$c" 2>/dev/null && ok "docs/cleanup.md has its title" || bad "docs/cleanup.md is missing or its title differs"
sec=$(awk '/^## Safety$/ {on=1; next} /^## / {on=0} on' "$r")
grep -qF '[What it leaves and how to remove it](docs/cleanup.md)' <<<"$sec" && ok "README's Safety links it" || bad "README's Safety does not link docs/cleanup.md"
grep -qF '](neckbeard-report.md#what-it-adds)' "$c" 2>/dev/null && ok "it links the report's list" || bad "docs/cleanup.md does not link the report's list"
grep -qx '## What it adds' "$n" && ok "the report has that heading" || bad "the report has no What it adds heading"
grep -qF '[What it leaves and how to remove it](cleanup.md)' "$n" && ok "the report links the page" || bad "the report does not link docs/cleanup.md"

rs_summary
