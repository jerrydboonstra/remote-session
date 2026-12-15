#!/usr/bin/env bash
# unit-lib-split.sh: the caller's side of remote-session lives in lib/caller-*.sh, and no file in bin/ or lib/ reaches 45,000 bytes
# (the convergence guard, so a later change can't grow one file back into the old single script). The guard is tried on a fixture
# first: a file of exactly 45,000 bytes is flagged and one of 44,999 is not. Then the real tree: the entry keeps the header, the
# resolve helper, --version, --help, capabilities and the loader, and holds none of the functions or command branches that moved.
# Reads files only: no tmux, ssh or claude. Usage: tests/unit-lib-split.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/size-guard.sh"
src=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
entry=$src/bin/remote-session

echo "== the guard flags a 45,000-byte file and passes a 44,999-byte one"
mkdir -p "$t/fx/bin" "$t/fx/lib"
head -c 44999 /dev/zero | tr '\0' x > "$t/fx/bin/remote-session"
head -c 45000 /dev/zero | tr '\0' x > "$t/fx/lib/caller-9-big.sh"
got=$(rs_oversize "$t/fx")
[ "$got" = "45000 $t/fx/lib/caller-9-big.sh" ] && ok "only the 45,000-byte file in lib/ is flagged" || bad "fixture: got '$got'"
head -c 45000 /dev/zero | tr '\0' x > "$t/fx/bin/remote-session"
[ "$(rs_oversize "$t/fx" | wc -l | tr -d ' ')" = 2 ] && ok "a 45,000-byte entry is flagged too" || bad "the entry at 45,000 bytes was not flagged"

echo "== every file in bin/ and lib/ is under 45,000 bytes"
got=$(rs_oversize "$src")
[ -z "$got" ] && ok "none reaches 45,000" || bad "over the limit: $got"

echo "== host-3-commands.sh keeps room for the next change: at most 40,000 bytes"
n=$(wc -c < "$src/lib/host-3-commands.sh" | tr -d ' ')
[ "$n" -le 40000 ] && ok "host-3-commands.sh is $n bytes" || bad "host-3-commands.sh is $n bytes, over 40,000"

echo "== the caller's side is in lib/caller-*.sh"
n=$(ls "$src"/lib/caller-*.sh 2>/dev/null | wc -l | tr -d ' ')
[ "$n" -ge 2 ] && ok "$n caller files" || bad "lib/ holds $n caller files, want 2 or more"
bad_names=$(cd "$src/lib" && ls caller-*.sh 2>/dev/null | grep -v -E '^caller-[0-9]+-[a-z0-9-]+\.sh$' || true)
[ -z "$bad_names" ] && ok "named caller-<n>-<part>.sh" || bad "odd names: $bad_names"

echo "== the entry holds none of what moved"
for pat in '^namecheck\(\)' '^remote\(\)' '^text_arg\(\)' '^here_first\(\)' '^NAME_RE=' '^  preflight\)' '^  cloud\)' '^  reload\)'; do
  if grep -q -E "$pat" "$entry"; then bad "the entry still has $pat"; else ok "the entry has no $pat"; fi
done
for pat in '^namecheck\(\)' '^remote\(\)' '^text_arg\(\)' '^here_first\(\)' '^NAME_RE=' '^  preflight\)' '^  cloud\)' '^  reload\)'; do
  grep -q -E "$pat" "$src"/lib/caller-*.sh 2>/dev/null && ok "lib/caller-*.sh has $pat" || bad "no caller file has $pat"
done

echo "== what the entry keeps"
for pat in '^die\(\)' '^usage\(\)' '^help_text\(\)' '^rs_root\(\)' 'capabilities' '^case \$cmd in --version\|version\)'; do
  grep -q -E -e "$pat" "$entry" && ok "the entry keeps $pat" || bad "the entry lost $pat"
done
rs_summary
