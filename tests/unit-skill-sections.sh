#!/usr/bin/env bash
# unit-skill-sections.sh: cutting SKILL.md into sections/ files lost nothing. Every non-blank line of the SKILL.md before the cut
# (the fixture tests/fixtures-skill/SKILL.before.md) appears in the SKILL.md and sections/*.md now, at least as many times as it
# did before; a heading may change level; the "---" and code-fence lines are left out. SKILL.md also names every sections/ file
# and stays under 20,000 bytes. Reads files only (no host, no tmux, no ssh).
# Usage: tests/unit-skill-sections.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")/.." && pwd)
sd=$here/skills/remote-session
old=$here/tests/fixtures-skill/SKILL.before.md
rs_tmpdir
# one normalised line per non-blank line: leading #s of a heading dropped, "---" and fence lines left out
norm() { cat "$@" | grep -vE '^(---|```.*)$' | sed -E 's/^#+ +//' | grep -v '^[[:space:]]*$'; }
norm "$old" | sort | uniq -c > "$t/old.counts"
norm "$sd/SKILL.md" "$sd"/sections/*.md | sort | uniq -c > "$t/new.counts"

echo "== every line of the old SKILL.md is still there, as many times as before"
lost=$(awk 'NR==FNR { sub(/^ +/, ""); n=$1; sub(/^[0-9]+ /, ""); new[$0]=n; next }
            { sub(/^ +/, ""); n=$1; sub(/^[0-9]+ /, ""); if (new[$0] + 0 < n) print n " x " substr($0, 1, 80) }' "$t/new.counts" "$t/old.counts")
total=$(wc -l < "$t/old.counts" | tr -d ' ')
[ -z "$lost" ] && ok "all $total distinct lines found at least as often as before" || bad "lost or short: $(head -5 <<<"$lost" | tr '\n' ';')"

echo "== SKILL.md names each sections file and is under budget"
for f in "$sd"/sections/*.md; do
  b=$(basename "$f"); grep -q "sections/$b" "$sd/SKILL.md" && ok "SKILL.md names sections/$b" || bad "SKILL.md does not name sections/$b"
done
sz=$(wc -c < "$sd/SKILL.md" | tr -d ' ')
[ "$sz" -lt 20000 ] && ok "SKILL.md is $sz bytes (under 20,000)" || bad "SKILL.md is $sz bytes"

echo "== no file under skills/ or lib/ says a busy message waits for the turn to end"
old=$(grep -rnE 'takes it when the turn ends|until its turn ends|as Claude does' "$sd" "$sd/../../lib" || true)
if [ -z "$old" ]; then ok "the old claim is gone"
else bad "the old claim is still there: $old"; fi
rs_summary
