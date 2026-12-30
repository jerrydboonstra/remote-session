#!/usr/bin/env bash
# integration-status-mod.sh: the status mod itself, run by Claude Code's own `claude plugin validate` and `claude plugin test`
# on the files the host writes (install_mod), with tests/mod/status.test.ts beside them. Both read local files only: no
# session, login or network. Where no claude of 2.1.287 or later is installed (the test hosts and CI) it checks only that
# install_mod writes the mod, says so and passes: a skip's exit 2 would fail every full run there. Usage: tests/integration-status-mod.sh
set -uo pipefail
. "$(dirname "$0")/lib/common.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
rs_tmpdir
( set -- "" idle; cat "$ROOT"/lib/host-[012]-*.sh > "$t/host-012.sh"; . "$t/host-012.sh"; install_mod "$t/mod" )
[ -s "$t/mod/hooks/register.js" ] && ok "install_mod writes the mod" || bad "install_mod wrote no hooks/register.js"
# without a claude to run them, the rest are left out, and the results line still counts the check above
command -v claude >/dev/null 2>&1 || { echo "skipped: needs a real claude, for claude plugin validate and test"; rs_summary; exit; }
v=$(claude --version 2>/dev/null | grep -m1 -oE '[0-9]+\.[0-9]+\.[0-9]+')
IFS=. read -r a b c <<<"${v:-0.0.0}"
(( a > 2 || (a == 2 && b > 1) || (a == 2 && b == 1 && c >= 287) )) || { echo "skipped: needs Claude Code 2.1.287 or later, this one is ${v:-unknown}"; rs_summary; exit; }
cp "$ROOT/tests/mod/status.test.ts" "$t/mod/hooks/" 2>/dev/null || bad "can't copy the mod's test"
out=$(claude plugin validate "$t/mod" 2>&1); rc=$?
if [ "$rc" = 0 ]; then ok "claude plugin validate passes"; else bad "validate: exit $rc: $(tail -n 40 <<<"$out" | tr '\n' ' ')"; fi
out=$(claude plugin test "$t/mod" 2>&1); rc=$?
if [ "$rc" = 0 ]; then ok "claude plugin test passes: $(tail -n 3 <<<"$out" | tr '\n' ' ')"; else bad "plugin test: exit $rc: $(tail -n 40 <<<"$out" | tr '\n' ' ')"; fi
rs_summary
