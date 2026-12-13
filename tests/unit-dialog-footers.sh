#!/usr/bin/env bash
# unit-dialog-footers.sh: the footer words that mark a dialog are one list in two places, and the two must agree. the host files'
# dialog_open reads a dialog by the "Esc to ..." hint on the pane's footer line (pane_footer); tests/live.sh can't call dialog_open, so it keeps its own
# copy in every grep that looks for a dialog's footer. Claude Code changed the footer ("Esc to cancel", then 2.1.327's
# "Esc to close", then 2.1.346's lowercase "esc"), and a live.sh that waited for the old words failed a run. This reads the alternation after "Esc to" or "[Ee]sc to" on dialog_open's
# line and on every matching pattern in live.sh, and fails when one differs or when either side yields none (so a rename can't pass
# it empty). It then runs the same comparison on a copy of live.sh with one footer changed, and expects it to fail.
# Offline; starts no tmux, ssh or claude. Usage: tests/unit-dialog-footers.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib/host-body.sh"
LIVE=$here/live.sh
rs_tmpdir
RS=$t/host.sh; rs_host_text "$here/.." > "$RS"   # dialog_open is in the host files, which are one text here
# sets_of <file> [line pattern]: each "Esc to ..." footer list on the lines matching the pattern, one per output line, as its words sorted
# and joined with "|" ("Esc to (cancel|close)" and "Esc to (close|cancel)" both print close|cancel; "Esc to cancel" prints cancel).
# "Esc to continue" or "Esc to close" on the Remote Control menu is read by rc_menu_open (tests/unit-rc-switch.sh), not here.
sets_of() {
  grep -E "${2:-.}" "$1" | grep -v '^[[:space:]]*#' | sed 's/\[Ee\]sc/Esc/g' | grep -oE 'Esc to (\([a-z|]+\)|[a-z]+)' | sed -E 's/^Esc to //; s/[()]//g' \
    | while read -r w; do tr '|' '\n' <<<"$w" | sort | paste -sd'|' -; done
}
# compare <bin file> <live file>: prints one problem per line; nothing when they agree
compare() {
  local b l want n=0
  b=$(sets_of "$1" '^dialog_open\(\)'); l=$(sets_of "$2")
  [ "$(grep -c . <<<"$b")" = 1 ] || { echo "dialog_open: found $(grep -c . <<<"$b") footer lists, want 1"; return; }
  [ -n "$l" ] || { echo "live.sh: no footer list found"; return; }
  want=$b
  while read -r x; do n=$((n+1)); [ "$x" = "$want" ] || echo "live.sh footer list $n is '$x', dialog_open's is '$want'"; done <<<"$l"
}
echo "== live.sh's footer lists are dialog_open's"
out=$(compare "$RS" "$LIVE")
[ -z "$out" ] && ok "every footer list in live.sh matches dialog_open's ($(sets_of "$RS" '^dialog_open\(\)'))" || bad "$out"
[ "$(sets_of "$LIVE" | grep -c .)" -ge 2 ] && ok "live.sh has at least two footer lists (the /help check and the no-dialog-left-open helper)" || bad "fewer than two footer lists found in live.sh"

echo "== live.sh reads the real 2.1.346 lowercase footers too"
patterns=$(grep -v '^[[:space:]]*#' "$LIVE" | grep -oE '(\[Ee\]|E|e)sc to (\([a-z|]+\)|[a-z]+)')
[ -n "$patterns" ] && ok "live.sh footer patterns found" || bad "no live.sh footer patterns"
while read -r pattern; do
  for screen in permission help; do
    grep -qE "$pattern" "$here/fixtures-dialog/$screen-2.1.346.screen" \
      && ok "$pattern matches $screen-2.1.346" || bad "$pattern misses $screen-2.1.346"
  done
  for hint in 'Esc to close' 'Esc to cancel'; do
    grep -qE "$pattern" <<<"$hint" && ok "$pattern matches $hint" || bad "$pattern misses $hint"
  done
  for hint in 'ESC to close' 'esc TO close' 'esc to CLOSE'; do
    grep -qE "$pattern" <<<"$hint" && bad "$pattern also matches $hint" || ok "$pattern rejects $hint"
  done
done <<<"$patterns"

echo "== the comparison bites"
sed 's/\[Ee\]sc/Esc/g' "$LIVE" > "$t/live-normalized.sh"
sed -E "s/Esc to \(cancel\|close\)/Esc to cancel/" "$t/live-normalized.sh" > "$t/drift-all.sh"
if cmp -s "$t/live-normalized.sh" "$t/drift-all.sh"; then
  # live.sh still has the old single footer: drift it the other way, by adding a word
  sed -E "s/Esc to cancel/Esc to (cancel|gone)/" "$t/live-normalized.sh" > "$t/drift-all.sh"
fi
[ -n "$(compare "$RS" "$t/drift-all.sh")" ] && ok "a live.sh with different footers fails" || bad "a drifted live.sh passed"
sed -E 's/Esc to//' "$t/live-normalized.sh" > "$t/none.sh"
[ -n "$(compare "$RS" "$t/none.sh")" ] && ok "a live.sh with no footer list fails (no empty pass)" || bad "a live.sh with none passed"
sed -E 's/\[Ee\]sc to|Esc to//' "$RS" > "$t/rs-none"
[ -n "$(compare "$t/rs-none" "$LIVE")" ] && ok "a bin with no footer list fails" || bad "a bin with none passed"
# one of two lists drifted: only that one is named
awk '/Esc to/ && !d { sub(/Esc to (\(cancel\|close\)|cancel)/, "Esc to gone"); d = 1 } { print }' "$t/live-normalized.sh" > "$t/one.sh"
[ "$(compare "$RS" "$t/one.sh" | grep -c .)" = 1 ] && ok "one drifted list in live.sh is named alone" || bad "one drifted list: $(compare "$RS" "$t/one.sh")"
rs_summary
