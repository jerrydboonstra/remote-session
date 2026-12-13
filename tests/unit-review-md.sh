#!/usr/bin/env bash
# unit-review-md.sh: review-only rules exist, stay short and ship with the plugin.
# Runs offline, starts no tmux, ssh or claude. Usage: tests/unit-review-md.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
root=$(cd "$(dirname "$0")/.." && pwd)
review=$root/REVIEW.md

echo "== REVIEW.md ships with the plugin"
if [ -f "$review" ]; then
  ok "REVIEW.md exists"
  lines=$(awk 'END { print NR }' "$review")
  [ "$lines" -le 40 ] && ok "REVIEW.md is at most 40 lines" || bad "REVIEW.md has $lines lines (limit 40)"
else
  bad "REVIEW.md is missing"
fi

# Published copies have no dev-only.txt. Match its globs too, as the export does.
excluded=
if [ -f "$root/dev-only.txt" ]; then
  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    case REVIEW.md in $pattern) excluded=$pattern ;; esac
  done < <(sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$root/dev-only.txt")
fi
[ -z "$excluded" ] && ok "REVIEW.md is not dev-only" || bad "REVIEW.md is excluded by dev-only.txt: $excluded"

rs_summary
