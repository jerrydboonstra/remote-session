#!/usr/bin/env bash
# unit-readme-state-files.sh: docs/cleanup.md (the page the README points at) names every file the code keeps under
# ~/.local/state/remote-session, and no other, so the page can't drift. The code's names are read from lib/ and bin/: every path
# under $STATE (or $st, the caller's name for the same folder), with whatever stands for the session's name written <name>. The
# page's are the backticked names in its table of that folder's files. A planted name
# in a copy shows the comparison fails. Reads files only (no host, no tmux, no ssh); bash 3.2 compatible.
# Usage: tests/unit-readme-state-files.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir

# debt: a file written another way (a bare $STATE/$1, ${STATE}, another variable) is not seen; read the names from a run of the code if one appears
# code_names <plugin folder>: one name a line, sorted and unique. A name's own temp copy (<name>.x.$$) is not a name of its own
code_names() {
  cat "$1"/lib/*.sh "$1"/bin/remote-session |
    grep -oE '\$(STATE|st)/(\$\{[^}]*\}|\$[A-Za-z0-9_]+|\*)?[A-Za-z0-9._-]+' |
    sed -E -e 's/^\$(STATE|st)\///' -e 's/^(\$\{[^}]*\}|\$[A-Za-z0-9_]+|\*)/<name>/' -e 's/\.$//' | sort -u
}
# page_names <page>: the first cell's backticked names of the table rows under the page's heading for the state folder
page_names() {
  awk '/^## Files in `~\/\.local\/state\/remote-session`$/ {st=1; next} /^## / {st=0} st && /^\|/' "$1" |
    awk -F'|' '{print $2}' | grep -oE '`[^`]+`' | tr -d '`' | sort -u
}
# differ <page> <plugin folder>: prints each name only one side has; returns 1 when there is one, or when either has none
differ() {
  page_names "$1" > "$t/doc"; code_names "$2" > "$t/code"
  comm -23 "$t/code" "$t/doc" | sed 's/^/only in the code: /'
  comm -13 "$t/code" "$t/doc" | sed 's/^/only on the page: /'
  [ -s "$t/doc" ] && [ -s "$t/code" ] && [ -z "$(comm -3 "$t/code" "$t/doc")" ]
}

page=$here/docs/cleanup.md
echo "== the state files docs/cleanup.md lists are the code's"
out=$(differ "$page" "$here" 2>/dev/null) && ok "the same $(wc -l < "$t/code" | tr -d ' ') names" || bad "they differ: $(tr '\n' ';' <<<"${out:-the page lists none}")"
for n in '<name>.events' '<name>.cloud' 'reply-hook.sh' 'reply-hooks.json' '<name>.asked' '<name>.turn' '<name>.reply'; do
  grep -qxF -- "$n" "$t/code" && ok "the code read finds $n" || bad "the code read misses $n"
done

echo "== a name the code gains, or the page gains, is caught"
mkdir -p "$t/p/lib" "$t/p/bin"; cp "$here"/lib/*.sh "$t/p/lib/"; cp "$here/bin/remote-session" "$t/p/bin/"; cp "$page" "$t/cleanup.md"
printf '%s\n' 'echo x > "$STATE/$1.planted"' >> "$t/p/lib/host-1-helpers.sh"
out=$(differ "$t/cleanup.md" "$t/p") && bad "a planted code name passed" || { grep -qxF 'only in the code: <name>.planted' <<<"$out" && ok "a planted code name is named" || bad "not named: $out"; }
awk '{print} /^## Files in / {print ""; print "| `<name>.ghost` | x | x |"}' "$page" > "$t/cleanup.md"
out=$(differ "$t/cleanup.md" "$here") && bad "a planted page name passed" || { grep -qxF 'only on the page: <name>.ghost' <<<"$out" && ok "a planted page name is named" || bad "not named: $out"; }

rs_summary
