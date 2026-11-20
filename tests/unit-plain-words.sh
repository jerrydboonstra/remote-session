#!/usr/bin/env bash
# unit-plain-words.sh: nothing under the plugin uses the jargon of the tool it grew up beside. A reader of the published
# plugin sees plain words: no "herd", no "Cat Herder" and no "meow" command, no "release line", in any case and in the hyphen,
# underscore and plural forms (Cat-Herder, herds). Every file is read except this one, which has to spell the words, and docs/integrating.md (see below). The words
# "item" and "queue" are ordinary English and stay out of the check; a person reads those. Private host and tool names are
# not listed here (a public file cannot hold them): the dev repo's `make guard-export` checks those from a list kept outside
# the repo. Runs offline, starts no tmux, ssh or claude. Usage: tests/unit-plain-words.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
self=tests/unit-plain-words.sh
pat='herds?|cat[ _-]?herders?|meows?|release[ _-]lines?'

echo "== no file under the plugin uses the herd words"
# docs/integrating.md is exempt too: its worked example names the product that drives remote-session, by the owner's choice (2026-11-19).
# Every other file is still checked.
hits=$(cd "$here" && grep -rnIiwE -- "$pat" . | sed 's|^\./||' | grep -v "^$self:" | grep -v '^docs/integrating\.md:')
[ -z "$hits" ] && ok "no file names them" || bad "jargon found:"$'\n'"$(cut -c1-160 <<<"$hits")"

echo "== the check finds each form (so a pass above means something)"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
for w in 'the herd' 'two herds' 'Cat Herder' 'Cat-Herder' 'cat_herder' 'a meow command' 'MEOW' 'the release line' 'Release-Line'; do
  printf 'a line\nthis has %s in it\n' "$w" > "$t/f"
  grep -nIiwE -- "$pat" "$t/f" >/dev/null && ok "found: $w" || bad "missed: $w"
done
for w in 'a shepherd' 'the herdsman' 'meowing' 'a line of release'; do
  printf 'a line\nthis has %s in it\n' "$w" > "$t/f"
  grep -nIiwE -- "$pat" "$t/f" >/dev/null && bad "wrongly found: $w" || ok "left alone: $w"
done
rs_summary
